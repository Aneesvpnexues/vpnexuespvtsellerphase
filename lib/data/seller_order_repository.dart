import 'package:flutter/foundation.dart';

import '../services/auth_flow.dart';
import 'api_config.dart';
import 'demo_orders.dart';
import 'order_errors.dart';
import 'order_store.dart';
import 'supabase_order_api.dart';

/// Loads the seller's orders from Supabase into [OrderStore] — the single
/// list every order screen renders from.
///
/// Modelled on `SellerProductRepository`: the sample catalog is shown first
/// so the screen is never empty, then the backend replaces it when it can be
/// reached. Any failure keeps whatever is already loaded, so an offline
/// seller still sees orders instead of an error.
class SellerOrderRepository {
  SellerOrderRepository({SupabaseOrderApi? api})
    : _api = api ?? SupabaseOrderApi();

  /// Shared instance used by the order screens for status writes, so one
  /// HTTP client serves the whole delivery flow.
  static final SellerOrderRepository instance = SellerOrderRepository();

  final SupabaseOrderApi _api;

  /// Fetches the signed-in seller's orders and stores them on [store].
  ///
  /// The demo catalog is kept as a testing/offline fallback. Once a real
  /// authenticated fetch succeeds, its response is authoritative even when it
  /// is empty: a seller with no orders must not keep seeing sample rows. A
  /// failed fetch keeps the current rows and records [OrderStore.loadError]
  /// for the empty/retry state instead of silently showing stale data.
  Future<void> refresh(OrderStore store) async {
    if (!store.hasOrders) {
      // First run / offline: sample orders with real item lines, so both
      // the list and the details screen have something to agree on.
      await store.setOrders(DemoOrders.catalog);
    }

    if (!ApiConfig.hasSupabaseCredentials) return;
    final String userId = AuthFlow.instance.firebaseUid?.trim() ?? '';
    if (userId.isEmpty) return;

    store.setLoading(true);
    try {
      _api.setUserId(userId);
      final List<Order> remote = await _api.fetchOrders();
      await store.setOrders(remote, authoritative: true);
    } catch (error) {
      debugPrint('Could not refresh orders: $error');
      store.setLoadError('Could not refresh orders.');
    } finally {
      store.setLoading(false);
    }
  }

  /// Moves an order to [status], locally first and then in Supabase.
  ///
  /// Used by Accepted / Confirmed / Rejected / Cancelled. Delivered keeps its
  /// own [markDelivered] path because that transition also captures the
  /// authoritative completion instant. The local stamp always happens so the
  /// UI works offline; a failed backend write leaves the local value in place
  /// and the next refresh picks the server row up.
  Future<void> updateStatus(
    String orderId,
    OrderStatus status, {
    Order? order,
  }) async {
    if (orderId.isEmpty) return;
    final OrderStore store = OrderStore.instance;
    final Order? source = order ?? store.orderById(orderId);
    final OrderStatus effective = store.statusOf(
      orderId,
      fallback: source?.status ?? status,
    );
    if (effective == status) return;

    await store.markOrder(orderId, status);

    // The live table uses a UUID for `id` and a text `order_id` (e.g.
    // "#ONa8a7c4"). Always PATCH by the stable business key.
    final String? businessKey = source?.orderId;
    final String backendOrderId = businessKey != null && businessKey.isNotEmpty
        ? businessKey
        : (source?.id.toString() ?? orderId);
    if (backendOrderId.isEmpty) return;
    if (!ApiConfig.hasSupabaseCredentials) return;
    final String? userId = AuthFlow.instance.firebaseUid?.trim();
    if (userId == null || userId.isEmpty) return;

    try {
      _api.setUserId(userId);
      final Order updated = await _api.updateOrderStatus(
        orderId: backendOrderId,
        status: status,
        expectedStatus: effective,
      );
      await store.applyRemoteOrder(updated);
    } catch (error) {
      // The local move still stands; a later refresh brings the server row.
      debugPrint('Could not sync order $orderId to $status: $error');
    }
  }

  /// Verifies the buyer's 4-digit completion code before the order moves to
  /// Confirmed (BUG-023).
  ///
  /// Online, the backend RPC performs the comparison and the status write in
  /// one locked transaction, so a wrong code can never advance the order.
  /// An order without a reachable backend fails closed instead of accepting
  /// any four digits.
  ///
  /// Throws [InvalidCompletionCodeException] for a wrong code and
  /// [PickupVerificationException] when the check itself could not run. The
  /// local status is only changed after the check succeeds.
  Future<Order> confirmPickup(
    String orderId,
    String code, {
    Order? order,
  }) async {
    if (orderId.isEmpty) {
      throw const PickupVerificationException('Order not found.');
    }

    final String normalized = code.trim();
    if (!RegExp(r'^[0-9]{4}$').hasMatch(normalized)) {
      throw const InvalidCompletionCodeException();
    }

    final OrderStore store = OrderStore.instance;
    final Order? source = order ?? store.orderById(orderId);
    final String backendOrderId = source != null && source.orderId.isNotEmpty
        ? source.orderId
        : orderId;

    final String? userId = AuthFlow.instance.firebaseUid?.trim();
    if (!ApiConfig.hasSupabaseCredentials || userId == null || userId.isEmpty) {
      throw const PickupVerificationException(
        'Internet needed to verify code.',
      );
    }

    _api.setUserId(userId);

    try {
      final Order updated = await _api.confirmOrderPickup(
        orderId: backendOrderId,
        code: normalized,
      );
      await store.applyRemoteOrder(updated);
      // The RPC response has no embedded order_items, so return the stored
      // row (which kept its items) rather than the bare response.
      return store.orderById(
            updated.orderId.isNotEmpty ? updated.orderId : backendOrderId,
          ) ??
          updated;
    } on InvalidCompletionCodeException {
      rethrow;
    } on PickupVerificationException {
      rethrow;
    } catch (error) {
      debugPrint('Could not verify pickup code for $orderId: $error');
      throw const PickupVerificationException(
        'Could not verify code. Try again.',
      );
    }
  }

  /// Marks an order Delivered and captures the exact completion time.
  ///
  /// The local stamp happens first so the UI (and SharedPreferences) always
  /// has a timestamp, even offline. When Supabase is reachable the backend
  /// row is updated too; its trigger owns `delivered_at`, and the returned
  /// row replaces the local fallback in [OrderStore]. A failed write never
  /// blocks the order flow (BUG-002).
  Future<void> markDelivered(String orderId, {Order? order}) async {
    if (orderId.isEmpty) return;
    final OrderStore store = OrderStore.instance;
    final Order? source = order ?? store.orderById(orderId);
    final OrderStatus effectiveStatus = store.statusOf(
      orderId,
      fallback: source?.status ?? OrderStatus.delivered,
    );
    final DateTime? alreadyRecorded =
        source?.deliveredAt ?? store.deliveredAtOf(orderId);
    if (effectiveStatus == OrderStatus.delivered && alreadyRecorded != null) {
      return;
    }

    await store.markDelivered(orderId, DateTime.now().toUtc());

    // The live table uses a UUID for `id` and a text `order_id` (e.g.
    // "#ONa8a7c4"). Always PATCH by the stable business key so the row is
    // actually found; the numeric `id` is only a fixture-era fallback.
    final String? businessKey = source?.orderId;
    final String backendOrderId = businessKey != null && businessKey.isNotEmpty
        ? businessKey
        : (source?.id.toString() ?? orderId);
    if (backendOrderId.isEmpty) return;
    if (!ApiConfig.hasSupabaseCredentials) return;
    final String? userId = AuthFlow.instance.firebaseUid?.trim();
    if (userId == null || userId.isEmpty) return;

    try {
      _api.setUserId(userId);
      final Order updated = await _api.updateOrderStatus(
        orderId: backendOrderId,
        status: OrderStatus.delivered,
        // A row that already says Delivered may only need its timestamp
        // backfilled, so it must not be filtered out.
        expectedStatus: effectiveStatus == OrderStatus.delivered
            ? null
            : effectiveStatus,
      );
      await store.applyRemoteOrder(updated);
    } catch (error) {
      // The local timestamp is still valid; retry happens on the next
      // genuine status change, and a later fetch refreshes the backend row.
      debugPrint('Could not sync delivered order $orderId: $error');
    }
  }
}
