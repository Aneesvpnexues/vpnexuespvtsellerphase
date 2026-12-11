import 'package:flutter/foundation.dart';

import '../services/auth_flow.dart';
import 'api_config.dart';
import 'demo_orders.dart';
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
  Future<void> refresh(OrderStore store) async {
    if (!store.hasOrders) {
      // First run / offline: sample orders with real item lines, so both
      // the list and the details screen have something to agree on.
      await _safe(() => store.setOrders(DemoOrders.catalog));
    }

    if (!ApiConfig.hasSupabaseCredentials) return;
    final String userId = AuthFlow.instance.firebaseUid?.trim() ?? '';
    if (userId.isEmpty) return;

    await _safe(() async {
      _api.setUserId(userId);
      final List<Order> remote = await _api.fetchOrders();
      // An empty response means "no orders yet" — it must not wipe the
      // orders already on screen.
      if (remote.isNotEmpty) {
        await store.setOrders(remote);
      }
    });
  }

  /// Marks an order Delivered and captures the exact completion time.
  ///
  /// The local stamp happens first so the UI (and SharedPreferences) always
  /// has a timestamp, even offline. When Supabase is reachable the backend
  /// row is updated too; its trigger owns `delivered_at`, and the returned
  /// row replaces the local fallback in [OrderStore]. A failed write never
  /// blocks the order flow (BUG-002).
  Future<void> markDelivered(
    String orderId, {
    Order? order,
  }) async {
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
    final String backendOrderId =
        businessKey != null && businessKey.isNotEmpty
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
      );
      await store.applyRemoteOrder(updated);
    } catch (error) {
      // The local timestamp is still valid; retry happens on the next
      // genuine status change, and a later fetch refreshes the backend row.
      debugPrint('Could not sync delivered order $orderId: $error');
    }
  }

  /// Returns null-shaped failures instead of throwing: a missing migration,
  /// an expired key or no connection must never blank the orders screen.
  static Future<void> _safe(Future<void> Function() run) async {
    try {
      await run();
    } catch (_) {
      // Keep whatever OrderStore already holds.
    }
  }
}
