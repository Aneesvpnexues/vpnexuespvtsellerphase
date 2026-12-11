import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A Supabase fetch is the source of truth. It must be able to correct a
/// stale local move (customer cancelled, another device accepted, an offline
/// write that never reached the server) instead of being overridden forever
/// by SharedPreferences.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Order order(String orderId, OrderStatus status) => Order(
    id: orderId.hashCode,
    orderId: orderId,
    buyerId: 'buyer-$orderId',
    sellerId: 'seller-1',
    totalAmount: 100,
    deliveryCharges: 0,
    status: status,
    pickupType: PickupType.buyerPickup,
    createdAt: DateTime.utc(2026, 12, 1, 8),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
  });

  test('authoritative fetch discards a stale local status override', () async {
    final OrderStore store = OrderStore.instance;
    await store.setOrders(<Order>[order('#STALE', OrderStatus.pending)]);
    await store.markOrder('#STALE', OrderStatus.accepted);

    expect(store.statusFor('#STALE'), OrderStatus.accepted);

    // The seller accepted locally, but the server row still says Pending
    // (the PATCH never landed). The refresh must show server truth.
    await store.setOrders(<Order>[
      order('#STALE', OrderStatus.pending),
    ], authoritative: true);

    expect(store.orderById('#STALE')!.status, OrderStatus.pending);
    expect(store.statusFor('#STALE'), isNull);

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('seller_order_statuses_v1'), '{}');
  });

  test('non-authoritative seed still keeps an offline local move', () async {
    final OrderStore store = OrderStore.instance;
    await store.setOrders(<Order>[order('#OFFLINE', OrderStatus.pending)]);
    await store.markOrder('#OFFLINE', OrderStatus.accepted);

    await store.setOrders(<Order>[order('#OFFLINE', OrderStatus.pending)]);

    expect(store.orderById('#OFFLINE')!.status, OrderStatus.accepted);
    expect(store.statusFor('#OFFLINE'), OrderStatus.accepted);
  });

  test(
    'an authoritative empty result clears demo rows and timestamps',
    () async {
      final OrderStore store = OrderStore.instance;
      await store.setOrders(<Order>[
        order('#DEMO1', OrderStatus.accepted),
        order('#DEMO2', OrderStatus.delivered),
      ]);
      await store.markDelivered('#DEMO2', DateTime.utc(2026, 12, 2, 9));

      await store.setOrders(const <Order>[], authoritative: true);

      expect(store.orders, isEmpty);
      expect(store.statusFor('#DEMO1'), isNull);
      expect(store.statusFor('#DEMO2'), isNull);
      expect(store.deliveredAtOf('#DEMO2'), isNull);
    },
  );

  test('setFeed does not erase a reported load failure', () async {
    final OrderStore store = OrderStore.instance;
    store.setLoadError('Could not refresh orders.');

    store.setFeed(const <OrderSummary>[
      OrderSummary(orderId: '#CACHED', status: OrderStatus.pending),
    ]);

    expect(store.loadError, 'Could not refresh orders.');

    // A successful replacement is what clears the error.
    await store.setOrders(const <Order>[]);
    expect(store.loadError, isNull);
  });
}
