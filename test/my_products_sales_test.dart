import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/data/product_store.dart';
import 'package:seller_app/screens/my_products_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
    OrderStore.instance.exitSampleMode();
    ProductStore.instance.clear();
  });

  testWidgets('My Products shows all delivered units sold for each product', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    ProductStore.instance.replaceAll(<Product>[
      const Product(
        id: '100',
        userId: 'seller-1',
        name: 'Test apples',
        category: 'Fruit',
        price: 10,
        unit: 'kg',
        quantity: 20,
        description: '',
        status: ProductStatus.active,
        photos: <ProductPhoto>[],
      ),
    ]);
    await OrderStore.instance.setOrders(<Order>[
      _order(id: '#DELIVERED', status: OrderStatus.delivered, quantity: 3),
      _order(id: '#PENDING', status: OrderStatus.pending, quantity: 20),
      _order(
        id: '#SECOND-DELIVERED',
        status: OrderStatus.delivered,
        quantity: 2,
      ),
    ]);

    await tester.pumpWidget(const MaterialApp(home: MyProductsScreen()));
    await tester.pump();

    expect(find.text('Total sold'), findsOneWidget);
    expect(find.text('5 sold'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Order _order({
  required String id,
  required OrderStatus status,
  required int quantity,
}) {
  return Order(
    id: id.hashCode,
    orderId: id,
    buyerId: 'buyer',
    sellerId: 'seller-1',
    totalAmount: quantity * 10,
    deliveryCharges: 0,
    status: status,
    pickupType: PickupType.buyerPickup,
    items: <OrderItem>[
      OrderItem(
        id: 1,
        orderId: 1,
        productId: 100,
        quantity: quantity,
        unit: 'kg',
        rate: 10,
        totalPrice: quantity * 10,
        productName: 'Test apples',
      ),
    ],
  );
}
