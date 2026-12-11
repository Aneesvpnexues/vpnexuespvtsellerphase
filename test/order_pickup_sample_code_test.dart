import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/demo_orders.dart';

import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/screens/order_pickup_code_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
  });

  testWidgets('does not show a test code for normal orders', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(412, 1098);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final Order sample = DemoOrders.catalog.firstWhere(
      (Order order) => order.orderId == '#NX4582',
    );
    await OrderStore.instance.setOrders(<Order>[sample]);

    await tester.pumpWidget(
      MaterialApp(
        home: OrderPickupCodeScreen(orderId: sample.orderId, order: sample),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('TEST CODE: 4582'), findsNothing);
  });
}
