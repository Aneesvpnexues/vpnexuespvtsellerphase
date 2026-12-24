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
    expect(find.text('You deliver to the buyer'), findsOneWidget);
    expect(find.text('You delivery to the buyer'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'BUG-032: blocks disabling the last delivery method on active product',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      bool updaterCalled = false;
      const Product product = Product(
        id: '101',
        userId: 'seller-1',
        name: 'Test apples',
        category: 'Fruit',
        price: 10,
        unit: 'kg',
        quantity: 20,
        description: '',
        status: ProductStatus.active,
        buyerPickupEnabled: true,
        deliveryEnabled: false,
        photos: <ProductPhoto>[],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ProductDetailsScreen(
            product: product,
            productUpdater: (Product updated) async {
              updaterCalled = true;
              return updated;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const ValueKey('buyer-pickup-toggle')),
      );
      await tester.tap(find.byKey(const ValueKey('buyer-pickup-toggle')));
      await tester.pumpAndSettle();

      expect(updaterCalled, isFalse);
      expect(
        find.text(
          'At least one delivery method is required for an active listing.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'BUG-039: back button label matches origin instead of hardcoding order',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const Product product = Product(
        id: '102',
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
        const MaterialApp(
          home: ProductDetailsScreen(
            product: product,
            backLabel: 'Go back to products',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Go back to products'), findsOneWidget);
      expect(find.text('Go back to order'), findsNothing);

      await tester.pumpWidget(
        const MaterialApp(home: ProductDetailsScreen(product: product)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Go back'), findsOneWidget);
      expect(find.text('Go back to order'), findsNothing);
    },
  );
}
