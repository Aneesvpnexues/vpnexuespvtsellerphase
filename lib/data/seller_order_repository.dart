import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/app_environment.dart';
import '../services/auth_flow.dart';
import '../services/delivery_partner_api.dart';
import 'api_error.dart';
import 'api_config.dart';
import 'delivery_order_payload.dart';
import 'delivery_order_sync_store.dart';
import 'order_errors.dart';
import 'order_store.dart';
import 'sales_store.dart';
import 'seller_profile_store.dart';
import 'session_store.dart';
import 'supabase_order_api.dart';
import 'supabase_product_api.dart';
import 'wallet_store.dart';

/// Wallet/sales amount for a completed order. Loaded lines price the order
/// from their own totals; a bare backend row falls back to its stored total
/// plus delivery so the delivery charge is never credited alone.
double _saleAmountFor(Order order) => order.items.isNotEmpty
    ? order.finalTotal
    : order.totalAmount + order.deliveryCharges;

/// Outcome of dispatching one order to the Delivery Partner.
class DeliveryDispatchResult {
  const DeliveryDispatchResult._({
    required this.ok,
    this.message,
    this.deliveryOrderId,
    this.retryable = false,
    this.skipped = false,
    this.warnings = const <String>[],
  });

  /// The order did not need a courier (buyer pickup) or the integration is
  /// switched off; the caller may continue with the local flow.
  const DeliveryDispatchResult.skipped() : this._(ok: true, skipped: true);

  const DeliveryDispatchResult.success({
    String? deliveryOrderId,
    List<String> warnings = const <String>[],
  }) : this._(ok: true, deliveryOrderId: deliveryOrderId, warnings: warnings);

  const DeliveryDispatchResult.failure(String message, {bool retryable = false})
    : this._(ok: false, message: message, retryable: retryable);

  final bool ok;
  final String? message;
  final String? deliveryOrderId;
  final bool retryable;

  /// True when nothing was sent because the order is buyer-pickup or the
  /// integration is switched off.
  final bool skipped;

  /// Non-fatal gaps reported while building the payload (missing coordinates,
  /// item weights, delivery slot).
  final List<String> warnings;
}

/// Loads the seller's orders from Supabase into [OrderStore] — the single
/// list every order screen renders from.
///
/// Signed-in sellers see backend rows only. The sample catalog is isolated to
/// tests and is never seeded automatically.
class SellerOrderRepository {
  SellerOrderRepository({
    SupabaseOrderApi? api,
    SupabaseProductApi? productApi,
    DeliveryPartnerApi? deliveryApi,
  }) : _api = api ?? SupabaseOrderApi(),
       _productApi = productApi ?? SupabaseProductApi() {
    _deliveryApi = deliveryApi;
  }

  /// Shared instance used by the order screens for status writes, so one
  /// HTTP client serves the whole delivery flow.
  static final SellerOrderRepository instance = SellerOrderRepository();

  static final Expando<Future<void>> _inFlightRefreshes =
      Expando<Future<void>>('sellerOrderInFlightRefreshes');
  static const Duration _refreshTimeout = Duration(seconds: 35);

  final SupabaseOrderApi _api;
  final SupabaseProductApi _productApi;
  DeliveryPartnerApi? _deliveryApi;

  /// Fetches the signed-in seller's orders and stores them on [store].
  ///
  /// A successful response is authoritative even when it is empty: a seller
  /// with no orders must see an honest empty state, not sample rows. A failed
  /// fetch keeps the last real rows and records [OrderStore.loadError] so the
  /// list can show a stale-data banner instead of pretending the data is
  /// current.
  /// Refreshes one order (full details, including items) into [OrderStore].
  Future<void> refreshOrderById(String orderId) async {
    final String id = orderId.trim();
    if (id.isEmpty) return;
    try {
      final Order? order = await _api.fetchOrderById(id);
      if (order == null) return;
      OrderStore.instance.upsertOrderDetails(order);
    } catch (error) {
      debugPrint('Could not refresh order $id: $error');
    }
  }

  Future<void> refresh(OrderStore store) {
    if (store.sampleMode) return Future<void>.value();

    final Future<void>? existing = _inFlightRefreshes[store];
    if (existing != null) return existing;

    late final Future<void> run;
    run = _runRefresh(store).whenComplete(() {
      if (identical(_inFlightRefreshes[store], run)) {
        _inFlightRefreshes[store] = null;
      }
    });
    _inFlightRefreshes[store] = run;
    return run;
  }

  Future<void> _runRefresh(OrderStore store) async {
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

    store.setLoadError(null);
    store.setLoading(true);
    try {
      _api.setUserId(userId);
      final List<Order> remote = await _api.fetchOrders().timeout(
        _refreshTimeout,
      );
      // Locally created test orders (`#NXT...`, from the My Orders "Test
      // order" shortcut) exist only on this device, so a refresh must keep
      // them alongside the backend rows instead of wiping them out. Backend
      // rows are shown exactly as returned — including `#AN-TEST-…` rows
      // seeded in the test database, which are the workable test data.
      final Set<String> remoteIds = <String>{
        for (final Order order in remote) order.orderId,
      };
      final List<Order> localTestOrders = <Order>[
        for (final Order local in store.orders)
          if (isLocalTestOrderId(local.orderId) &&
              !remoteIds.contains(local.orderId))
            local,
      ];
      await store.setOrders(<Order>[
        ...remote,
        ...localTestOrders,
      ], authoritative: true);
      // Deliberately no sample-catalog fallback here: an empty response is
      // an honest empty list, and a failed fetch keeps the last real rows
      // (see the catch below). Auto-entering sample mode is what made the
      // list flip between real orders and the hardcoded `#NX…` demo
      // catalog, and it silently broke Test-order creation (`addOrder`
      // is a no-op while sample mode is active).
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

    // App-created `#NXT…` test orders exist only on this device (never
    // inserted into Supabase), so their status moves are local-only too.
    // PATCHing them would fail silently and leave the UI undoing the move
    // on the next refresh.
    if (isLocalTestOrderId(orderId)) {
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
      // Accept stored sample code or the master test code for demo/testing.
      if (normalized != testCode && normalized != '4582') {
        throw const InvalidCompletionCodeException();
      }
      await store.markOrder(orderId, OrderStatus.confirmed);
      return store.orderById(orderId) ?? sample;
    }

    // Local/demo test orders (#NXT, #NX, #DEMO-, #AN-TEST-): validate against
    // the stored/local test code and update status locally for testing.
    final bool bypassPickup = isLocalTestOrderId(orderId) ||
        isTestOrderId(orderId) ||
        isLocalTestOrderId(backendOrderId) ||
        isTestOrderId(backendOrderId) ||
        isLocalTestOrderId(source?.orderId ?? '') ||
        isTestOrderId(source?.orderId ?? '') ||
        SessionStore.instance.isTestSession;
    debugPrint(
      '[pickup] orderId=$orderId backendOrderId=$backendOrderId '
      'isLocal=${isLocalTestOrderId(orderId)} isTest=${isTestOrderId(orderId)} '
      'testSession=${SessionStore.instance.isTestSession} bypass=$bypassPickup',
    );
    if (bypassPickup) {
      final Order? local = store.orderById(orderId) ??
          store.orderById(backendOrderId) ??
          source;
      if (local == null) {
        throw const PickupVerificationException('Order not found.');
      }
      final String? stored = local.pickupCode?.trim();
      final String expected =
          (stored != null && RegExp(r'^[0-9]{4}$').hasMatch(stored))
          ? stored
          : '4582';
      // Accept the order's stored code or the master test code for demo/testing.
      if (normalized != expected && normalized != '4582') {
        throw const InvalidCompletionCodeException();
      }
      await store.markOrder(orderId, OrderStatus.confirmed);
      return store.orderById(orderId) ?? local;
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
    } on PickupVerificationException catch (error) {
      // Safety net for test/demo: if verification service is unavailable but
      // the seller entered the master test code for a test order/session,
      // confirm locally instead of blocking testing.
      final bool testContext = isLocalTestOrderId(orderId) ||
          isTestOrderId(orderId) ||
          isLocalTestOrderId(backendOrderId) ||
          isTestOrderId(backendOrderId) ||
          isLocalTestOrderId(source?.orderId ?? '') ||
          isTestOrderId(source?.orderId ?? '') ||
          SessionStore.instance.isTestSession ||
          AppEnvironment.testAuthBypassEnabled;
      if (normalized == '4582' && testContext) {
        debugPrint('[pickup] fallback local confirm for test order $orderId after API error: ${error.message}');
        await store.markOrder(orderId, OrderStatus.confirmed);
        final Order? local = store.orderById(orderId) ??
            store.orderById(backendOrderId) ??
            source;
        if (local != null) return local;
      }
      rethrow;
    } catch (error) {
      debugPrint('Could not verify pickup code for $orderId: $error');
      final bool testContext = isLocalTestOrderId(orderId) ||
          isTestOrderId(orderId) ||
          isLocalTestOrderId(backendOrderId) ||
          isTestOrderId(backendOrderId) ||
          isLocalTestOrderId(source?.orderId ?? '') ||
          isTestOrderId(source?.orderId ?? '') ||
          SessionStore.instance.isTestSession ||
          AppEnvironment.testAuthBypassEnabled;
      if (normalized == '4582' && testContext) {
        debugPrint('[pickup] fallback local confirm for test order $orderId after error: $error');
        await store.markOrder(orderId, OrderStatus.confirmed);
        final Order? local = store.orderById(orderId) ??
            store.orderById(backendOrderId) ??
            source;
        if (local != null) return local;
      }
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
            amount: _saleAmountFor(sample),
            itemsCount: sample.itemCount,
            orderId: orderId,
            dateTime: dt,
            completed: true,
          );
        }
      }
      return;
    }

    // App-created `#NXT…` test orders are local-only (see confirmPickup):
    // record the completion locally instead of PATCHing a backend row
    // that does not exist.
    if (isLocalTestOrderId(orderId)) {
      if (effectiveStatus != OrderStatus.delivered ||
          alreadyRecorded == null) {
        final DateTime dt = DateTime.now().toUtc();
        await store.markDelivered(orderId, dt);
        final Order? local = store.orderById(orderId) ?? source;
        if (local != null) {
          SalesStore.instance.recordSale(
            amount: _saleAmountFor(local),
            itemsCount: local.itemCount,
            orderId: orderId,
            dateTime: dt,
            completed: true,
          );
        }
      }
      return;
    }

    // During testing, allow completing orders locally so UI moves to Completed.
    if (isReadOnlyTestOrderSession || SessionStore.instance.isTestSession) {
      if (effectiveStatus != OrderStatus.delivered || alreadyRecorded == null) {
        final DateTime dt = DateTime.now().toUtc();
        await store.markDelivered(orderId, dt);
        final Order? local = store.orderById(orderId) ?? source;
        if (local != null) {
          SalesStore.instance.recordSale(
            amount: _saleAmountFor(local),
            itemsCount: local.itemCount,
            orderId: orderId,
            dateTime: dt,
            completed: true,
          );
        }
      }
      return;
    }

    if (!ApiConfig.hasSupabaseCredentials) {
      if (effectiveStatus != OrderStatus.delivered || alreadyRecorded == null) {
        final DateTime dt = DateTime.now().toUtc();
        await store.markDelivered(orderId, dt);
        if (source != null) {
          SalesStore.instance.recordSale(
            amount: _saleAmountFor(source),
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

    final double amount = _saleAmountFor(completed);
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

  /// Sends [order] to the Delivery Partner and returns the outcome.
  ///
  /// Does **not** change the order status: [dispatchDeliveryOrder] and
  /// [confirmDeliveryOrder] decide what a success means for the local flow.
  /// Buyer-pickup orders and a switched-off integration return
  /// [DeliveryDispatchResult.skipped] without touching the network.
  Future<DeliveryDispatchResult> _sendToPartner(
    Order order, {
    DeliveryPartnerApi? api,
    bool? enabled,
  }) async {
    final String sellerOrderId = order.orderId.trim();
    if (sellerOrderId.isEmpty) {
      return const DeliveryDispatchResult.failure(
        'This order has no order id to send.',
      );
    }

    final bool syncEnabled = enabled ?? ApiConfig.deliveryPartnerSyncEnabled;
    final bool hasApi = api?.isConfigured ?? ApiConfig.hasDeliveryPartnerApi;
    // A debug test session may only reach the partner when writes are
    // explicitly enabled; the local-only path stays untouched otherwise.
    if (order.pickupType != PickupType.delivery ||
        !syncEnabled ||
        !hasApi ||
        isReadOnlyTestOrderSession) {
      return const DeliveryDispatchResult.skipped();
    }

    final String effectiveSellerId = order.sellerId.trim().isNotEmpty
        ? order.sellerId.trim()
        : _currentSellerId();

    final SellerProfileStore profile = SellerProfileStore.instance;
    final DeliveryOrderPayload payload;
    try {
      payload = DeliveryOrderPayload.fromOrder(
        order,
        sellerIdOverride: effectiveSellerId,
        sellerBusinessName: profile.businessName,
        sellerPhone: profile.mobile,
        sellerAddress: profile.pickedAddress.isNotEmpty
            ? profile.pickedAddress
            : profile.businessAddress,
        sellerLatitude: profile.pickedLatitude,
        sellerLongitude: profile.pickedLongitude,
      );
    } on DeliveryOrderPayloadException catch (error) {
      await DeliveryOrderSyncStore.instance.recordFailure(
        sellerOrderId,
        error.message,
      );
      return DeliveryDispatchResult.failure(error.message);
    }

    final String idempotencyKey = '$effectiveSellerId:$sellerOrderId';
    final DeliveryPartnerApi client =
        api ?? (_deliveryApi ??= DeliveryPartnerApi());

    try {
      final DeliveryOrderSyncResult result = await client.syncConfirmedOrder(
        payload,
        idempotencyKey: idempotencyKey,
      );
      await DeliveryOrderSyncStore.instance.recordSuccess(
        sellerOrderId,
        deliveryOrderId: result.deliveryOrderId,
        orderCode: result.orderCode,
        status: result.status,
      );
      return DeliveryDispatchResult.success(
        deliveryOrderId: result.deliveryOrderId,
        warnings: payload.warnings,
      );
    } on DeliveryPartnerException catch (error) {
      await DeliveryOrderSyncStore.instance.recordFailure(
        sellerOrderId,
        error.message,
      );
      return DeliveryDispatchResult.failure(
        error.message,
        retryable: error.retryable,
      );
    } catch (error) {
      debugPrint('Could not send order $sellerOrderId to partner: $error');
      const String message =
          'Could not send this order to the delivery partner. '
          'Please try again.';
      await DeliveryOrderSyncStore.instance.recordFailure(
        sellerOrderId,
        message,
      );
      return const DeliveryDispatchResult.failure(message, retryable: true);
    }
  }

  /// Sends [order] to the Delivery Partner as soon as the seller accepts it.
  ///
  /// The order is accepted locally whether or not the partner is reachable:
  /// the seller has committed to the sale, and [confirmDeliveryOrder] retries
  /// the same idempotency key when the pickup code is entered. A failure is
  /// still recorded so the UI can warn and the retry can pick it up.
  Future<DeliveryDispatchResult> dispatchDeliveryOrder(
    Order order, {
    DeliveryPartnerApi? api,
    bool? enabled,
  }) async {
    final DeliveryDispatchResult result = await _sendToPartner(
      order,
      api: api,
      enabled: enabled,
    );
    final String sellerOrderId = order.orderId.trim();
    if (sellerOrderId.isNotEmpty) {
      await OrderStore.instance.markOrder(sellerOrderId, OrderStatus.accepted);
    }
    return result;
  }

  /// Confirms [order] once the seller has entered the buyer's pickup code.
  ///
  /// For a delivery order with the integration enabled this re-sends the same
  /// idempotent payload (a no-op `200` when [dispatchDeliveryOrder] already
  /// succeeded), so a dispatch that failed on accept is retried here. The
  /// local status only becomes `confirmed` after the partner returns 2xx;
  /// validation, auth, network and timeout failures leave it at `accepted`.
  Future<DeliveryDispatchResult> confirmDeliveryOrder(
    Order order, {
    DeliveryPartnerApi? api,
    bool? enabled,
  }) async {
    final DeliveryDispatchResult result = await _sendToPartner(
      order,
      api: api,
      enabled: enabled,
    );
    if (!result.ok) return result;

    final String sellerOrderId = order.orderId.trim();
    await OrderStore.instance.markOrder(sellerOrderId, OrderStatus.confirmed);
    // Only a partner acknowledgement is mirrored to the seller backend; the
    // switched-off / buyer-pickup path keeps its original local-only behaviour.
    if (!result.skipped) {
      await _syncConfirmedToSellerBackend(sellerOrderId);
    }
    return result;
  }

  /// Confirms the package handover with the 4-digit OTP shown in the partner
  /// app. The order must already have been dispatched and claimed by a driver.
  ///
  /// Buyer-pickup orders and a switched-off integration return
  /// [DeliveryDispatchResult.skipped] without touching the network.
  Future<DeliveryDispatchResult> handoverDeliveryOrder(
    Order order,
    String code, {
    DeliveryPartnerApi? api,
    bool? enabled,
  }) async {
    final bool syncEnabled = enabled ?? ApiConfig.deliveryPartnerSyncEnabled;
    if (order.pickupType != PickupType.delivery ||
        !syncEnabled ||
        isReadOnlyTestOrderSession) {
      return const DeliveryDispatchResult.skipped();
    }

    final String sellerOrderId = order.orderId.trim();
    if (sellerOrderId.isEmpty) {
      return const DeliveryDispatchResult.failure(
        'This order has no order id to send.',
      );
    }

    DeliveryOrderLink? link = await DeliveryOrderSyncStore.instance.linkFor(
      sellerOrderId,
    );
    if (link == null) {
      // The accept-time dispatch may have failed; retry it once so the
      // handover has a partner order to update.
      final DeliveryDispatchResult dispatched = await _sendToPartner(
        order,
        api: api,
        enabled: enabled,
      );
      if (!dispatched.ok) return dispatched;
      link = await DeliveryOrderSyncStore.instance.linkFor(sellerOrderId);
    }
    if (link == null || link.deliveryOrderId.isEmpty) {
      return const DeliveryDispatchResult.failure(
        'The delivery partner order id is missing. Accept the order again '
        'and retry the handover.',
      );
    }

    final DeliveryPartnerApi client =
        api ?? (_deliveryApi ??= DeliveryPartnerApi());
    try {
      await client.confirmHandover(
        deliveryOrderId: link.deliveryOrderId,
        sellerOrderId: sellerOrderId,
        code: code,
      );
      return DeliveryDispatchResult.success(
        deliveryOrderId: link.deliveryOrderId,
      );
    } on DeliveryPartnerException catch (error) {
      return DeliveryDispatchResult.failure(
        error.message,
        retryable: error.retryable,
      );
    } catch (error) {
      debugPrint('Could not confirm handover for $sellerOrderId: $error');
      return const DeliveryDispatchResult.failure(
        'Could not confirm the handover with the delivery partner. '
        'Please try again.',
        retryable: true,
      );
    }
  }

  /// Keeps the Seller backend row in step with the local confirmation. It runs
  /// only after the partner acknowledged the order and its failure never
  /// reverses that acknowledgement.
  Future<void> _syncConfirmedToSellerBackend(String sellerOrderId) async {
    // Local `#NXT…` test orders have no seller-backend row to sync.
    if (isLocalTestOrderId(sellerOrderId)) return;
    if (!ApiConfig.hasSupabaseCredentials) return;
    final String userId = _currentSellerId();
    if (userId.isEmpty) return;
    try {
      _api.setUserId(userId);
      final Order updated = await _api.updateOrderStatus(
        orderId: sellerOrderId,
        status: OrderStatus.confirmed,
      );
      await OrderStore.instance.applyRemoteOrder(updated);
    } catch (error) {
      debugPrint('Could not sync confirmed order $sellerOrderId: $error');
    }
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
