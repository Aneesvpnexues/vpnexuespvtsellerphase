import 'package:flutter/foundation.dart';

import '../services/auth_flow.dart';
import 'order_store.dart';
import 'supabase_order_api.dart';

/// Loads the seller's orders from the backend into [OrderStore].
class SellerOrderRepository {
  SellerOrderRepository({SupabaseOrderApi? api})
      : _api = api ?? SupabaseOrderApi();

  /// Shared instance used by the order screens for status writes, so one
  /// HTTP client serves the whole delivery flow.
  static final SellerOrderRepository instance = SellerOrderRepository();

  final SupabaseOrderApi _api;

  /// Fetches the seller's orders and stores them on [store].
  Future<void> refresh(OrderStore store) async {
    final String userId = AuthFlow.instance.firebaseUid?.trim() ?? '';

    await _safe(() async {
      if (userId.isNotEmpty) {
        _api.setUserId(userId);
      }
      final List<Order> remote = await _api.fetchOrders();
      await store.setOrders(remote);
    });
  }

  /// Marks an order Delivered and captures the exact completion time.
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

    final String? businessKey = source?.orderId;
    final String backendOrderId =
        businessKey != null && businessKey.isNotEmpty
            ? businessKey
            : (source?.id.toString() ?? orderId);
    if (backendOrderId.isEmpty) return;
    final String? userId = AuthFlow.instance.firebaseUid?.trim();

    try {
      _api.setUserId(userId);
      final Order updated = await _api.updateOrderStatus(
        orderId: backendOrderId,
        status: OrderStatus.delivered,
      );
      await store.applyRemoteOrder(updated);
    } catch (error) {
      debugPrint('Could not sync delivered order $orderId: $error');
    }
  }

  static Future<void> _safe(Future<void> Function() run) async {
    try {
      await run();
    } catch (_) {
      // Keep whatever OrderStore already holds.
    }
  }
}
