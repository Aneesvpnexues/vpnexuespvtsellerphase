import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/screens/my_orders_screen.dart';

void main() {
  testWidgets('MyOrdersScreen renders order cards, icons, and tabs without overflow', (
    WidgetTester tester,
  ) async {
    OrderStore.instance.setOrders(<Order>[
      Order(
        id: 1,
        orderId: '#NX1001',
        buyerId: 'b1',
        sellerId: 's1',
        totalAmount: 450,
        deliveryCharges: 30,
        status: OrderStatus.pending,
        pickupType: PickupType.delivery,
        buyerName: 'Very Long Store Name That Should Ellipsize Cleanly Without Overlap',
        createdAt: DateTime(2026, 12, 10, 10, 30),
        items: const <OrderItem>[
          OrderItem(
            id: 1,
            orderId: 1,
            productId: 1,
            quantity: 2,
            unit: 'kg',
            rate: 100,
            totalPrice: 200,
            productName: 'Tomatoes',
          ),
          OrderItem(
            id: 2,
            orderId: 1,
            productId: 2,
            quantity: 1,
            unit: 'kg',
            rate: 250,
            totalPrice: 250,
            productName: 'Onions',
          ),
        ],
      ),
    ]);

    await tester.pumpWidget(
      const MaterialApp(
        home: MyOrdersScreen(),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.storefront_outlined), findsOneWidget);
    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(find.byIcon(Icons.filter_list), findsOneWidget);
    expect(find.byIcon(Icons.receipt_long_outlined), findsOneWidget);
    expect(find.text('#NX1001'), findsOneWidget);
  });
}
