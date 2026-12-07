import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/auth_flow.dart';
import '../services/delivery_partner_api.dart';
import 'api_config.dart';
import 'delivery_order_payload.dart';
import 'delivery_order_sync_store.dart';
import 'demo_orders.dart';
import 'order_store.dart';
import 'seller_profile_store.dart';
import 'session_store.dart';
import 'supabase_order_api.dart';
import 'supabase_product_api.dart';
import 'wallet_store.dart';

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
  }) : this._(
         ok: true,
         deliveryOrderId: deliveryOrderId,
         warnings: warnings,
       );

  const DeliveryDispatchResult.failure(
    String message, {
    bool retryable = false,
  }) : this._(ok: false, message: message, retryable: retryable);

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
/// Modelled on `SellerProductRepository`: the sample catalog is shown first
/// so the screen is never empty, then the backend replaces it when it can be
/// reached. Any failure keeps whatever is already loaded, so an offline
/// seller still sees orders instead of an error.
class SellerOrderRepository {
  SellerOrderRepository({
    SupabaseOrderApi? api,
    DeliveryPartnerApi? deliveryApi,
  }) : _api = api ?? SupabaseOrderApi() {
    _deliveryApi = deliveryApi;
  }

  /// Shared instance used by the order screens for status writes, so one
  /// HTTP client serves the whole delivery flow.
  static final SellerOrderRepository instance = SellerOrderRepository();

  final SupabaseOrderApi _api;
  DeliveryPartnerApi? _deliveryApi;

  /// Fetches the signed-in seller's orders and stores them on [store].
  Future<void> refresh(OrderStore store) async {
    if (!store.hasOrders) {
      // First run / offline: sample orders with real item lines, so both
      // the list and the details screen have something to agree on.
      await _safe(() => store.setOrders(DemoOrders.catalog));
    }

    if (!ApiConfig.hasSupabaseCredentials) return;
    final String userId = _currentSellerId();
    if (userId.isEmpty && !ApiConfig.includeUnassignedOrders) return;

    await _safe(() async {
      _api.setUserId(userId);
      final List<Order> remote = await _api.fetchOrders();
      // An empty response means "no orders yet" — it must not wipe the
      // orders already on screen. Locally created test orders are kept even
      // when Supabase returns its own rows, so the test flow survives a
      // refresh.
      if (remote.isNotEmpty) {
        final Map<String, Order> merged = <String, Order>{
          for (final Order order in remote) order.orderId: order,
        };
        for (final Order local in store.orders) {
          if (local.orderId.startsWith('#NXT') &&
              !merged.containsKey(local.orderId)) {
            merged[local.orderId] = local;
          }
        }
        await store.setOrders(merged.values.toList());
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
    final Order? creditedOrder = source ?? store.orderById(orderId);
    if (creditedOrder != null) {
      unawaited(_recordOrderCredit(creditedOrder));
    }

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
    final String userId = _currentSellerId();
    if (userId.isEmpty && !ApiConfig.includeUnassignedOrders) return;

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
    if (order.pickupType != PickupType.delivery || !syncEnabled || !hasApi) {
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
      await OrderStore.instance.markOrder(
        sellerOrderId,
        OrderStatus.accepted,
      );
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
    await OrderStore.instance.markOrder(
      sellerOrderId,
      OrderStatus.confirmed,
    );
    unawaited(_recordOrderCredit(order));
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
    if (order.pickupType != PickupType.delivery || !syncEnabled) {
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

  Future<void> _recordOrderCredit(Order order) async {
    final String sellerOrderId = order.orderId.trim();
    final double amount = order.finalTotal;
    if (sellerOrderId.isEmpty || amount <= 0) return;

    final bool alreadyCredited = WalletStore.instance.hasCreditForOrder(
      sellerOrderId,
    );
    WalletStore.instance.recordOrderSale(
      orderId: sellerOrderId,
      amount: amount,
      dateTime: order.deliveredAt ?? DateTime.now(),
    );
    if (alreadyCredited || !ApiConfig.hasSupabaseCredentials) return;

    final String userId = _currentSellerId();
    if (userId.isEmpty) return;

    final SupabaseProductApi productApi = SupabaseProductApi();
    try {
      await productApi.insertTransaction(
        type: 'credit',
        amount: amount,
        title: 'Order $sellerOrderId completed',
        orderId: sellerOrderId,
      );
      unawaited(WalletStore.instance.refresh());
    } catch (error) {
      debugPrint('Could not record transaction for $sellerOrderId: $error');
    } finally {
      productApi.close();
    }
  }

  /// Keeps the Seller backend row in step with the local confirmation. It runs
  /// only after the partner acknowledged the order and its failure never
  /// reverses that acknowledgement.
  Future<void> _syncConfirmedToSellerBackend(String sellerOrderId) async {
    if (!ApiConfig.hasSupabaseCredentials) return;
    final String userId = _currentSellerId();
    if (userId.isEmpty && !ApiConfig.includeUnassignedOrders) return;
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
  /// persisted session UID. Both apps key orders by this value.
  static String _currentSellerId() {
    final String? firebaseUid = AuthFlow.instance.firebaseUid;
    if (firebaseUid != null && firebaseUid.trim().isNotEmpty) {
      return firebaseUid.trim();
    }
    return SessionStore.instance.uid.trim();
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
