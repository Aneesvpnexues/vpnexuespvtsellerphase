import 'package:flutter/foundation.dart';

import '../services/app_environment.dart';
import '../services/auth_flow.dart';
import 'api_error.dart';
import 'api_config.dart';
import 'order_errors.dart';
import 'order_store.dart';
import 'session_store.dart';
import 'supabase_order_api.dart';
import 'supabase_product_api.dart';
import 'sales_store.dart';
import 'wallet_store.dart';

/// Loads the seller's orders from Supabase into [OrderStore] — the single
/// list every order screen renders from.
///
/// Signed-in sellers see backend rows only. The sample catalog is isolated to
/// tests and is never seeded automatically.
class SellerOrderRepository {
  SellerOrderRepository({SupabaseOrderApi? api, SupabaseProductApi? productApi})
    : _api = api ?? SupabaseOrderApi(),
      _productApi = productApi ?? SupabaseProductApi();

  /// Shared instance used by the order screens for status writes, so one
  /// HTTP client serves the whole delivery flow.
  static final SellerOrderRepository instance = SellerOrderRepository();

  final SupabaseOrderApi _api;
  final SupabaseProductApi _productApi;

  /// Fetches the signed-in seller's orders and stores them on [store].
  ///
  /// A successful response is authoritative even when it is empty: a seller
  /// with no orders must see an honest empty state, not sample rows. A failed
  /// fetch keeps the last real rows and records [OrderStore.loadError] so the
  /// list can show a stale-data banner instead of pretending the data is
  /// current.
  Future<void> refresh(OrderStore store) async {
    if (store.sampleMode) return;

    if (!ApiConfig.hasSupabaseCredentials) {
      store.setLoadError('Could not reach the orders service.');
      return;
    }
    final String userId = _currentSellerId();
    if (userId.isEmpty) {
      store.setLoadError('Please sign in again to view your orders.');
      return;
    }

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
    if (!effective.canTransitionTo(status)) {
      debugPrint(
        '[orders] ignored invalid status move for $orderId: '
        '${effective.value} -> ${status.value}',
      );
      return;
    }

    // Sample mode is local-only: a sample order must never PATCH a real row.
    if (store.sampleMode) {
      await store.markOrder(orderId, status);
      return;
    }

    if (isReadOnlyTestOrderSession) {
      store.setLoadError(
        'Development test orders are read-only. Sign in with Firebase OTP to change an order.',
      );
      return;
    }

    await store.markOrder(orderId, status);

    // The live table uses a UUID for `id` and a text `order_id` (e.g.
    // "#ONa8a7c4"). Always PATCH by the stable business key.
    final String? businessKey = source?.orderId;
    final String backendOrderId = businessKey != null && businessKey.isNotEmpty
        ? businessKey
        : (source?.id.toString() ?? orderId);
    if (backendOrderId.isEmpty) return;
    if (!ApiConfig.hasSupabaseCredentials) return;
    final String userId = _currentSellerId();
    if (userId.isEmpty) return;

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

    if (store.sampleMode) {
      final Order? sample = store.orderById(orderId);
      final String? testCode = store.samplePickupCodeFor(orderId);
      if (sample == null || testCode == null) {
        throw const PickupVerificationException(
          'Pickup verification is unavailable for this sample order.',
        );
      }
      if (normalized != testCode) throw const InvalidCompletionCodeException();
      await store.markOrder(orderId, OrderStatus.confirmed);
      return store.orderById(orderId) ?? sample;
    }

    if (isReadOnlyTestOrderSession) {
      throw const PickupVerificationException(
        'Development test orders are read-only. Sign in with Firebase OTP to confirm pickup.',
      );
    }

    final String? userId = AppEnvironment.testDataWritesEnabled
        ? _currentSellerId()
        : AuthFlow.instance.firebaseUid?.trim();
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
  /// Live completion and its wallet credit are persisted before the screen
  /// moves to Completed. Both writes are retry-safe; local samples remain
  /// isolated from the backend.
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

    if (effectiveStatus != OrderStatus.delivered &&
        !effectiveStatus.canTransitionTo(OrderStatus.delivered)) {
      // The order is not confirmed yet — a stale slide/retry must never jump
      // it straight to Delivered or write a completion time.
      debugPrint(
        '[orders] ignored delivery for $orderId from ${effectiveStatus.value}',
      );
      return;
    }

    // Sample mode records the completion locally and never PATCHes a real row.
    if (store.sampleMode) {
      if (effectiveStatus != OrderStatus.delivered ||
          alreadyRecorded == null ||
          source == null) {
        final DateTime dt = DateTime.now().toUtc();
        await store.markDelivered(orderId, dt);
        final Order? sample = store.orderById(orderId) ?? source;
        if (sample != null) {
          SalesStore.instance.recordSale(
            amount: sample.finalTotal,
            itemsCount: sample.itemCount,
            orderId: orderId,
            dateTime: dt,
            completed: true,
          );
        }
      }
      return;
    }

    if (isReadOnlyTestOrderSession) {
      throw const ApiException(
        'Development test orders are read-only. Sign in with Firebase OTP to complete an order.',
      );
    }

    if (!ApiConfig.hasSupabaseCredentials) {
      if (effectiveStatus != OrderStatus.delivered || alreadyRecorded == null) {
        final DateTime dt = DateTime.now().toUtc();
        await store.markDelivered(orderId, dt);
        if (source != null) {
          SalesStore.instance.recordSale(
            amount: source.finalTotal,
            itemsCount: source.itemCount,
            orderId: orderId,
            dateTime: dt,
            completed: true,
          );
        }
      }
      return;
    }

    // The live table uses a UUID for `id` and a text `order_id` (e.g.
    // "#ONa8a7c4"). Always PATCH by the stable business key so the row is
    // actually found; the numeric `id` is only a fixture-era fallback.
    final String? businessKey = source?.orderId;
    final String backendOrderId = businessKey != null && businessKey.isNotEmpty
        ? businessKey
        : (source?.id.toString() ?? orderId);
    final String userId = _currentSellerId();
    if (userId.isEmpty) {
      throw const ApiException('Please sign in again to complete this order.');
    }

    _api.setUserId(userId);
    _productApi.userId = userId;

    Order completed =
        source ??
        Order(
          id: 0,
          orderId: backendOrderId,
          buyerId: '',
          sellerId: userId,
          totalAmount: 0,
          deliveryCharges: 0,
          status: OrderStatus.delivered,
          pickupType: PickupType.buyerPickup,
        );

    if (effectiveStatus != OrderStatus.delivered || alreadyRecorded == null) {
      try {
        completed = await _api.updateOrderStatus(
          orderId: backendOrderId,
          status: OrderStatus.delivered,
          expectedStatus: effectiveStatus == OrderStatus.delivered
              ? null
              : effectiveStatus,
        );
      } on StaleOrderStatusException {
        final Order? remote = await _api.fetchOrderById(backendOrderId);
        if (remote?.status != OrderStatus.delivered) rethrow;
        completed = remote!;
      }
    }

    final double amount = completed.items.isNotEmpty
        ? completed.finalTotal
        : completed.totalAmount + completed.deliveryCharges;
    await _productApi.insertTransaction(
      type: 'credit',
      amount: amount,
      title: 'Order $backendOrderId completed',
      orderId: backendOrderId,
      createdAt: completed.deliveredAt ?? DateTime.now().toUtc(),
    );
    SalesStore.instance.recordSale(
      amount: amount,
      itemsCount: completed.itemCount,
      orderId: backendOrderId,
      dateTime: completed.deliveredAt ?? DateTime.now().toUtc(),
      completed: true,
    );
    await store.applyRemoteOrder(completed);
    await WalletStore.instance.refresh();
  }

  /// Firebase UID when the OTP flow created one, otherwise the locally
  /// persisted session UID. A debug test-auth session has neither, so it uses
  /// the separately resolved server owner id. That id is allowed only when
  /// all three debug flags are active and is never a Firebase identity.
  static String _currentSellerId() {
    if (AppEnvironment.testAuthBypassEnabled) {
      final String ownerId = SessionStore.instance.serverDataOwnerId;
      if (SessionStore.instance.isTestSession && ownerId.isNotEmpty) {
        return ownerId;
      }
    }
    final String? firebaseUid = AuthFlow.instance.firebaseUid;
    if (firebaseUid != null && firebaseUid.trim().isNotEmpty) {
      return firebaseUid.trim();
    }
    final String uid = SessionStore.instance.uid.trim();
    if (uid.isNotEmpty) return uid;
    return SessionStore.instance.localUserId.trim();
  }

  /// A no-SMS debug session is read-only unless the separate test-data-write
  /// flag is enabled. This is public for screens to render a clear,
  /// non-tappable state when only reads are authorized.
  static bool get isReadOnlyTestOrderSession =>
      AppEnvironment.testOrderReadsEnabled &&
      !AppEnvironment.testDataWritesEnabled &&
      SessionStore.instance.isTestSession &&
      SessionStore.instance.serverDataOwnerId.isNotEmpty;
}
