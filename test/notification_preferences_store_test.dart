import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/app_storage.dart';
import 'package:seller_app/data/notification_preferences_store.dart';

import 'support/fake_key_value_store.dart';

/// BUG-020: the Stock alerts switch must keep its value after the Settings
/// screen is closed, and after the app is relaunched.
void main() {
  late FakeKeyValueStore storage;

  /// Stands in for a relaunch: a brand-new store reading the same storage.
  NotificationPreferencesStore relaunch() {
    final NotificationPreferencesStore store =
        NotificationPreferencesStore();
    store.attachStorage(storage);
    return store;
  }

  setUp(() {
    storage = FakeKeyValueStore();
  });

  test('defaults match the original Settings screen', () {
    final NotificationPreferencesStore store = relaunch();

    expect(store.newOrders.value, isTrue);
    expect(store.stockAlerts.value, isFalse);
  });

  test('stock alerts is written to storage and restored on relaunch', () async {
    final NotificationPreferencesStore store = relaunch();
    store.setStockAlerts(true);
    await Future<void>.delayed(Duration.zero);

    final Map<String, dynamic> saved =
        jsonDecode(storage.values[StorageKeys.notificationPreferencesKey]!)
            as Map<String, dynamic>;
    expect(saved['stockAlerts'], isTrue);
    expect(saved['newOrders'], isTrue);

    expect(relaunch().stockAlerts.value, isTrue);
  });

  test('turning stock alerts back off survives the next relaunch', () async {
    final NotificationPreferencesStore store = relaunch();
    store.setStockAlerts(true);
    await Future<void>.delayed(Duration.zero);
    store.setStockAlerts(false);
    await Future<void>.delayed(Duration.zero);

    expect(relaunch().stockAlerts.value, isFalse);
  });

  test('new orders preference is retained alongside stock alerts', () async {
    final NotificationPreferencesStore store = relaunch();
    store.setNewOrders(false);
    await Future<void>.delayed(Duration.zero);

    expect(relaunch().newOrders.value, isFalse);
    expect(relaunch().stockAlerts.value, isFalse);
  });

  test('a corrupt record falls back to the defaults', () {
    storage.values[StorageKeys.notificationPreferencesKey] = 'not-json';

    final NotificationPreferencesStore store = relaunch();
    expect(store.newOrders.value, isTrue);
    expect(store.stockAlerts.value, isFalse);
  });
}
