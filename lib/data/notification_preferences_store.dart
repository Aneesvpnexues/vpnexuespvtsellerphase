import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'app_storage.dart';

/// The seller's notification switches, restored from local storage at boot.
///
/// The Settings screen used to keep these values in its own `setState`, so
/// popping and reopening the screen recreated them from the defaults. Keeping
/// them here — and writing every change through [KeyValueStore] — makes a
/// preference survive both navigation and an app restart.
///
/// Like the other local preferences this is device-wide: it is deliberately
/// not tied to [StorageKeys.sessionKey], so signing out never discards it.
class NotificationPreferencesStore {
  NotificationPreferencesStore();

  static final NotificationPreferencesStore instance =
      NotificationPreferencesStore();

  /// Defaults match the original Settings screen: new orders on, low-stock
  /// alerts off.
  final ValueNotifier<bool> newOrders = ValueNotifier<bool>(true);
  final ValueNotifier<bool> stockAlerts = ValueNotifier<bool>(false);

  KeyValueStore? _storage;

  /// Attaches persistent [storage] and restores the saved switches. Called
  /// once from `main()` before the first frame, so Settings never has to
  /// await a reload or flash the default values.
  void attachStorage(KeyValueStore storage) {
    _storage = storage;

    final Map<String, dynamic> saved = _decode(
      storage.readString(StorageKeys.notificationPreferencesKey),
    );

    final Object? savedNewOrders = saved['newOrders'];
    final Object? savedStockAlerts = saved['stockAlerts'];

    newOrders.value =
        savedNewOrders is bool ? savedNewOrders : true;
    stockAlerts.value =
        savedStockAlerts is bool ? savedStockAlerts : false;
  }

  void setNewOrders(bool enabled) {
    if (newOrders.value == enabled) return;
    newOrders.value = enabled;
    unawaited(_persist());
  }

  void setStockAlerts(bool enabled) {
    if (stockAlerts.value == enabled) return;
    stockAlerts.value = enabled;
    unawaited(_persist());
  }

  Future<void> _persist() async {
    final KeyValueStore? storage = _storage;
    if (storage == null) return;
    try {
      await storage.writeString(
        StorageKeys.notificationPreferencesKey,
        jsonEncode(<String, bool>{
          'newOrders': newOrders.value,
          'stockAlerts': stockAlerts.value,
        }),
      );
    } catch (_) {
      // Best effort: the in-memory switch still applies even when preferences
      // are unavailable (e.g. a widget test without a platform channel).
    }
  }

  static Map<String, dynamic> _decode(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const <String, dynamic>{};
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {
      // Corrupt record — fall back to the defaults.
    }
    return const <String, dynamic>{};
  }
}
