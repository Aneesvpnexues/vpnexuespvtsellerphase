import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures/demo_orders.dart';

import 'package:seller_app/data/order_filter.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/screens/my_orders_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The five tabs group the six seller states:
/// Pending, Active (Accepted + Confirmed), Completed, Closed
/// (Rejected + Cancelled), and All (everything).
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
    buyerName: 'Buyer',
  );

  final List<Order> allOrders = <Order>[
    order('#NX1001', OrderStatus.pending),
    order('#NX1002', OrderStatus.accepted),
    order('#NX1003', OrderStatus.confirmed),
    order('#NX1004', OrderStatus.delivered),
    order('#NX1005', OrderStatus.rejected),
    order('#NX1006', OrderStatus.cancelled),
  ];

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
    OrderStore.instance.enterSampleMode(allOrders);
  });

  Future<void> pumpOrders(WidgetTester tester, {Widget? screen}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: screen ?? const MyOrdersScreen()),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapFilter(WidgetTester tester, String name) async {
    await tester.tap(find.byKey(ValueKey<String>('order-filter-$name')));
    await tester.pumpAndSettle();
  }

  void expectVisible(Map<String, bool> expectations) {
    expectations.forEach((String orderId, bool visible) {
      expect(
        find.textContaining(orderId),
        visible ? findsOneWidget : findsNothing,
        reason: '$orderId visibility',
      );
    });
  }

  testWidgets('All shows every status including closed orders', (
    WidgetTester tester,
  ) async {
    await pumpOrders(tester);

    expect(OrderStore.instance.orders, hasLength(allOrders.length));
    expect(
      find.byKey(const ValueKey<String>('order-card-#NX1001')),
      findsOneWidget,
    );
    expectVisible(<String, bool>{
      '#NX1001': true,
      '#NX1002': true,
      '#NX1003': true,
      '#NX1004': true,
      '#NX1005': true,
      '#NX1006': true,
    });
  });

  testWidgets('All orders are grouped by lifecycle priority', (
    WidgetTester tester,
  ) async {
    await OrderStore.instance.setOrders(<Order>[
      allOrders[5],
      allOrders[4],
      allOrders[3],
      allOrders[2],
      allOrders[1],
      allOrders[0],
    ]);
    await pumpOrders(tester);

    final List<String> expectedPriority = <String>[
      '#NX1001',
      '#NX1002',
      '#NX1003',
      '#NX1004',
      '#NX1005',
      '#NX1006',
    ];
    final List<double> topOffsets = expectedPriority
        .map(
          (String orderId) =>
              tester.getTopLeft(find.textContaining(orderId)).dy,
        )
        .toList();

    for (int index = 1; index < topOffsets.length; index++) {
      expect(topOffsets[index - 1], lessThan(topOffsets[index]));
    }
  });

  testWidgets('Pending contains only pending orders', (
    WidgetTester tester,
  ) async {
    await pumpOrders(tester);
    await tapFilter(tester, 'pending');

    expectVisible(<String, bool>{
      '#NX1001': true,
      '#NX1002': false,
      '#NX1003': false,
      '#NX1004': false,
      '#NX1005': false,
      '#NX1006': false,
    });
  });

  testWidgets('Active groups accepted and confirmed with exact pills', (
    WidgetTester tester,
  ) async {
    await pumpOrders(tester);
    await tapFilter(tester, 'active');

    expectVisible(<String, bool>{
      '#NX1001': false,
      '#NX1002': true,
      '#NX1003': true,
      '#NX1004': false,
      '#NX1005': false,
      '#NX1006': false,
    });
    expect(find.text('Accepted'), findsOneWidget);
    expect(find.text('Confirmed'), findsOneWidget);
  });

  testWidgets('Completed and Closed own the finished states', (
    WidgetTester tester,
  ) async {
    await pumpOrders(tester);

    await tapFilter(tester, 'completed');
    expectVisible(<String, bool>{
      '#NX1001': false,
      '#NX1002': false,
      '#NX1003': false,
      '#NX1004': true,
      '#NX1005': false,
      '#NX1006': false,
    });

    await tapFilter(tester, 'closed');
    expectVisible(<String, bool>{
      '#NX1001': false,
      '#NX1002': false,
      '#NX1003': false,
      '#NX1004': false,
      '#NX1005': true,
      '#NX1006': true,
    });
    expect(find.text('Rejected'), findsOneWidget);
    expect(find.text('Cancelled'), findsOneWidget);
  });

  testWidgets('switching tabs clears notification focus', (
    WidgetTester tester,
  ) async {
    await pumpOrders(
      tester,
      screen: const MyOrdersScreen(
        focusOrderIds: <String>['#NX1001'],
        focusStatus: OrderStatus.pending,
      ),
    );

    expectVisible(<String, bool>{
      '#NX1001': true,
      '#NX1002': false,
      '#NX1006': false,
    });

    await tapFilter(tester, 'all');

    expectVisible(<String, bool>{
      '#NX1001': true,
      '#NX1002': true,
      '#NX1003': true,
      '#NX1004': true,
      '#NX1005': true,
      '#NX1006': true,
    });
  });

  testWidgets('dashboard shortcut opens with Active selected', (
    WidgetTester tester,
  ) async {
    await pumpOrders(
      tester,
      screen: const MyOrdersScreen(initialFilter: OrderFilter.active),
    );

    expectVisible(<String, bool>{
      '#NX1001': false,
      '#NX1002': true,
      '#NX1003': true,
      '#NX1004': false,
      '#NX1005': false,
      '#NX1006': false,
    });
  });

  testWidgets('local fixtures do not expose test labels in the order list', (
    WidgetTester tester,
  ) async {
    OrderStore.instance.enterSampleMode(DemoOrders.catalog);
    await pumpOrders(tester);

    expect(OrderStore.instance.sampleMode, isTrue);
    expect(
      OrderStore.instance.orders.map((Order order) => order.orderId),
      contains('#NX4581'),
    );
    expect(find.textContaining('#NX4581'), findsOneWidget);
    expect(find.textContaining('TEST'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('order-filter-button')),
      findsOneWidget,
    );
    expect(DemoOrders.testCodeFor('#NX4581'), '4581');

    await tester.tap(find.byKey(const ValueKey<String>('order-filter-button')));
    await tester.pumpAndSettle();
    expect(find.text('Filter orders'), findsOneWidget);
    expect(find.text('Return to live orders'), findsNothing);
  });

  testWidgets('cached orders show a stale-data banner and retry action', (
    WidgetTester tester,
  ) async {
    OrderStore.instance.exitSampleMode();
    await OrderStore.instance.setOrders(allOrders);
    OrderStore.instance.setLoadError('Could not refresh orders.');
    await pumpOrders(tester);

    expect(
      find.byKey(const ValueKey<String>('orders-stale-data-banner')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('orders-retry')), findsOneWidget);
    expect(find.textContaining('#NX1001'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('orders-retry')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('orders-stale-data-banner')),
      findsOneWidget,
    );
    expect(find.textContaining('#NX1001'), findsOneWidget);
  });
}
