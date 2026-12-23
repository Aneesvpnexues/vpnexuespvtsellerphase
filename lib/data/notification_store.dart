import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'kyc_store.dart';
import 'notification_preferences_store.dart';
import 'order_store.dart';
import 'product_store.dart';

/// Kinds of notification this app can show. The list itself is derived from
/// live app state; read flags are the only thing persisted on this device.
enum NotificationKind { newOrders, storeVerified, lowStock }

class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.read,
    this.orderIds = const <String>[],
    this.orderCount = 0,
  });

  final String id;
  final NotificationKind kind;
  final bool read;
  final List<String> orderIds;
  final int orderCount;

  /// Read state is keyed to the exact set of orders a notice covers. A later
  /// pending order therefore makes "new orders" unread again instead of
  /// inheriting the old read flag.
  String get readKey =>
      kind == NotificationKind.newOrders && orderIds.isNotEmpty
      ? _keyFor(id, orderIds)
      : id;
}

/// Order-independent key for a notification covering a set of item ids.
String _keyFor(String id, List<String> ids) {
  final List<String> sorted = List<String>.of(ids)..sort();
  return '$id:${sorted.join(',')}';
}

/// Single source of truth for the notification list and its unread badge.
///
/// The "new orders" entry is built from the actual pending orders published
/// by [OrderStore] (with local status moves applied), so neither its count
/// nor its order ids can be an arbitrary UI literal. Read state is stored in
/// SharedPreferences — no backend table or API is assumed to exist.
class NotificationStore extends ChangeNotifier {
  NotificationStore._() {
    _ready = _load();
    OrderStore.instance.addListener(_onOrdersChanged);
    KycStore.instance.addListener(_onOrdersChanged);
    ProductStore.instance.addListener(_onOrdersChanged);
    NotificationPreferencesStore.instance.stockAlerts.addListener(_onOrdersChanged);
  }

  static final NotificationStore instance = NotificationStore._();

  static const String newOrdersId = 'new_orders';
  static const String storeVerifiedId = 'store_verified';
  static const String lowStockId = 'low_stock';
  static const String _storageKey = 'seller_notification_reads_v1';

  Set<String> _readIds = <String>{};
  late final Future<void> _ready;

  Future<void> get ready => _ready;

  void _onOrdersChanged() => notifyListeners();

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? saved = prefs.getString(_storageKey);
      if (saved != null && saved.isNotEmpty) {
        final List<dynamic> decoded = jsonDecode(saved) as List<dynamic>;
        _readIds = decoded.whereType<String>().toSet();
      }
    } catch (_) {
      // Notifications remain usable in memory when local storage is absent.
    }
    notifyListeners();
  }

  /// Currently visible notifications, newest-relevant first.
  List<AppNotification> get notifications {
    final List<AppNotification> result = <AppNotification>[];
    final List<String> newIds = OrderStore.instance.newOrderIds;
    if (newIds.isNotEmpty) {
      result.add(
        AppNotification(
          id: newOrdersId,
          kind: NotificationKind.newOrders,
          orderCount: newIds.length,
          orderIds: newIds,
          read: _readIds.contains(_keyFor(newOrdersId, newIds)),
        ),
      );
    }
    if (NotificationPreferencesStore.instance.stockAlerts.value) {
      final List<String> lowStockIds = ProductStore.instance.products
          .where((Product p) => p.isLowStock)
          .map((Product p) => p.id)
          .toList(growable: false);
      if (lowStockIds.isNotEmpty) {
        result.add(
          AppNotification(
            id: lowStockId,
            kind: NotificationKind.lowStock,
            orderCount: lowStockIds.length,
            orderIds: lowStockIds,
            read: _readIds.contains(_keyFor(lowStockId, lowStockIds)),
          ),
        );
      }
    }
    if (KycStore.instance.isStoreVerified) {
      result.add(
        AppNotification(
          id: storeVerifiedId,
          kind: NotificationKind.storeVerified,
          read: _readIds.contains(storeVerifiedId),
        ),
      );
    }
    return result;
  }

  /// Badge value shown on Home. Only notifications still on screen count.
  int get unreadCount =>
      notifications.where((AppNotification item) => !item.read).length;

  Future<void> markRead(String id) async {
    if (id.isEmpty || !_readIds.add(id)) return;
    await _persist();
    notifyListeners();
  }

  /// Opening the notification list counts as reading it; the badge clears
  /// immediately and stays clear when Home is rebuilt.
  Future<void> markAllRead() async {
    final Set<String> ids = notifications
        .map((AppNotification item) => item.readKey)
        .toSet();
    if (ids.every(_readIds.contains)) return;
    _readIds.addAll(ids);
    await _persist();
    notifyListeners();
  }

  Future<void> clear() async {
    _readIds.clear();
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey, jsonEncode(_readIds.toList()));
    } catch (_) {
      // Keep the in-memory read state even when persistence is unavailable.
    }
  }

  /// Test-only reset so badge/read-state cases start from a clean slate.
  @visibleForTesting
  Future<void> reset() async {
    _readIds.clear();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(_storageKey);
    } catch (_) {
      // Nothing to remove when preferences are unavailable.
    }
    notifyListeners();
  }
}
