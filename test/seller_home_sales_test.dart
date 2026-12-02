import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/data/sales_store.dart';
import 'package:seller_app/screens/seller_home_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Seller_033: the Sales Overview breakdown must come from the same order
/// records as the rest of the app, including statuses that are neither
/// complete nor in progress.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Order makeOrder(String orderId, OrderStatus status) => Order(
    id: orderId.hashCode,
    orderId: orderId,
    buyerId: 'buyer-$orderId',
    sellerId: 'seller-1',
    totalAmount: 100,
    deliveryCharges: 0,
    status: status,
    pickupType: PickupType.buyerPickup,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
    OrderStore.instance.setLoading(false);
    OrderStore.instance.setLoadError(null);
    SalesStore.instance.period = SalesPeriod.month;
  });

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: SellerHomeScreen()));
    // The dashboard has decorative animation controllers; one frame is enough
    // to build the derived counts without waiting for indefinite settling.
    await tester.pump();
  }

  Finder statText(String key, String value) => find.descendant(
    of: find.byKey(ValueKey<String>(key)),
    matching: find.text(value),
  );

  test('every status is counted in exactly one dashboard group', () async {
    await OrderStore.instance.setOrders(<Order>[
      makeOrder('#S001', OrderStatus.pending),
      makeOrder('#S002', OrderStatus.accepted),
      makeOrder('#S003', OrderStatus.confirmed),
      makeOrder('#S004', OrderStatus.delivered),
      makeOrder('#S005', OrderStatus.rejected),
      makeOrder('#S006', OrderStatus.cancelled),
    ]);

    final OrderCounts counts = OrderStore.instance.dashboardCounts;
    expect(counts.total, 6);
    expect(counts.complete, 1);
    expect(counts.progress, 3);
    expect(counts.other, 2);
    expect(counts.grouped, counts.total);
    expect(counts.isConsistent, isTrue);

    // BUG-001 numbers are unchanged by the new breakdown.
    expect(OrderStore.instance.activeOrdersCount, 1);
    expect(OrderStore.instance.newOrdersCount, 1);
  });

  test(
    'status transitions move counts and notify dashboard listeners',
    () async {
      await OrderStore.instance.setOrders(<Order>[
        makeOrder('#S100', OrderStatus.pending),
      ]);
      expect(OrderStore.instance.dashboardCounts.progress, 1);

      int notifications = 0;
      void listener() => notifications++;
      OrderStore.instance.addListener(listener);
      addTearDown(() => OrderStore.instance.removeListener(listener));

      await OrderStore.instance.markOrder('#S100', OrderStatus.delivered);
      expect(OrderStore.instance.dashboardCounts.complete, 1);
      expect(OrderStore.instance.dashboardCounts.progress, 0);

      await OrderStore.instance.markOrder('#S100', OrderStatus.cancelled);
      expect(OrderStore.instance.dashboardCounts.other, 1);
      expect(OrderStore.instance.dashboardCounts.complete, 0);
      expect(notifications, greaterThanOrEqualTo(2));
    },
  );

  test('feed and loaded orders for the same id are counted once', () async {
    await OrderStore.instance.setOrders(<Order>[
      makeOrder('#S200', OrderStatus.pending),
    ]);
    OrderStore.instance.setFeed(<OrderSummary>[
      const OrderSummary(orderId: '#S200', status: OrderStatus.accepted),
      const OrderSummary(orderId: '#S201', status: OrderStatus.delivered),
    ]);

    final OrderCounts counts = OrderStore.instance.dashboardCounts;
    expect(counts.total, 2);
    expect(counts.progress, 1);
    expect(counts.complete, 1);
    expect(counts.other, 0);
  });

  testWidgets('empty orders show real zeros, not the old demo numbers', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester);

    expect(statText('home-sales-orders', '0'), findsOneWidget);
    expect(statText('home-sales-complete', '0'), findsOneWidget);
    expect(statText('home-sales-progress', '0'), findsOneWidget);
    expect(statText('home-sales-other', '0'), findsOneWidget);
    expect(find.text('0/0 no orders yet'), findsOneWidget);
    expect(find.text('148'), findsNothing);
    expect(find.text('138'), findsNothing);
    expect(find.text('8'), findsNothing);
  });

  testWidgets('loading and failed loads show a placeholder instead of counts', (
    WidgetTester tester,
  ) async {
    OrderStore.instance.setLoading(true);
    await pumpHome(tester);

    expect(statText('home-sales-orders', '\u2014'), findsOneWidget);
    expect(statText('home-sales-complete', '\u2014'), findsOneWidget);
    expect(statText('home-sales-progress', '\u2014'), findsOneWidget);
    expect(statText('home-sales-other', '\u2014'), findsOneWidget);
    expect(find.text('\u2014 loading orders'), findsOneWidget);

    OrderStore.instance.setLoading(false);
    OrderStore.instance.setLoadError('offline');
    await tester.pump();

    expect(statText('home-sales-orders', '\u2014'), findsOneWidget);
    expect(find.text('\u2014 orders unavailable'), findsOneWidget);

    OrderStore.instance.setFeed(<OrderSummary>[
      const OrderSummary(orderId: '#S400', status: OrderStatus.pending),
    ]);
    await tester.pump();

    expect(statText('home-sales-orders', '1'), findsOneWidget);
    expect(statText('home-sales-progress', '1'), findsOneWidget);
    expect(OrderStore.instance.loadError, isNull);
  });
}
