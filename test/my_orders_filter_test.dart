import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
    buyerName: 'Buyer $orderId',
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
    await OrderStore.instance.setOrders(allOrders);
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
        find.text(orderId),
        visible ? findsOneWidget : findsNothing,
        reason: '$orderId visibility',
      );
    });
  }

  testWidgets('All shows every status including closed orders', (
    WidgetTester tester,
  ) async {
    await pumpOrders(tester);

    expectVisible(<String, bool>{
      '#NX1001': true,
      '#NX1002': true,
      '#NX1003': true,
      '#NX1004': true,
      '#NX1005': true,
      '#NX1006': true,
    });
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
}
