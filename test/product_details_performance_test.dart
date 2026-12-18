import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/product_store.dart';
import 'package:seller_app/screens/product_details_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('empty performance state fits without overflowing its card', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(412, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const Product product = Product(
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
    );

    await tester.pumpWidget(
      const MaterialApp(home: ProductDetailsScreen(product: product)),
    );
    await tester.pump();

    expect(find.text('Your first buyers are on their way'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
