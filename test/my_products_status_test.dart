import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/data/product_store.dart';
import 'package:seller_app/screens/my_products_screen.dart';
import 'package:seller_app/screens/seller_home_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
    OrderStore.instance.exitSampleMode();
    ProductStore.instance.clear();
  });

  Product product(String id, String name, ProductStatus status,
      {int quantity = 5}) {
    return Product(
      id: id,
      userId: 'seller-1',
      name: name,
      category: 'Fruit',
      price: 10,
      unit: 'kg',
      quantity: quantity,
      description: '',
      status: status,
      photos: const <ProductPhoto>[],
    );
  }

  testWidgets('filter tabs narrow the product list by status', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    ProductStore.instance.replaceAll(<Product>[
      product('1', 'Apples', ProductStatus.active),
      product('2', 'Milk', ProductStatus.outOfStock, quantity: 0),
      product('3', 'Bread', ProductStatus.draft),
    ]);

    await tester.pumpWidget(const MaterialApp(home: MyProductsScreen()));
    await tester.pump();

    expect(find.text('Apples'), findsOneWidget);
    expect(find.text('Milk'), findsOneWidget);
    expect(find.text('Bread'), findsOneWidget);

    await tester.tap(find.byKey(const Key('products-filter-active')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('Apples'), findsOneWidget);
    expect(find.text('Milk'), findsNothing);
    expect(find.text('Bread'), findsNothing);

    await tester.ensureVisible(
      find.byKey(const Key('products-filter-out-of-stock')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('products-filter-out-of-stock')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('Apples'), findsNothing);
    expect(find.text('Milk'), findsOneWidget);
    expect(find.text('Bread'), findsNothing);

    await tester.ensureVisible(
      find.byKey(const Key('products-filter-draft')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('products-filter-draft')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('Apples'), findsNothing);
    expect(find.text('Milk'), findsNothing);
    expect(find.text('Bread'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('product rows show name, id, quantity, status tag and total sold', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    ProductStore.instance.replaceAll(<Product>[
      product('100', 'Test apples', ProductStatus.active),
      product('101', 'Draft item', ProductStatus.draft),
      product('102', 'Out of stock item', ProductStatus.outOfStock, quantity: 0),
    ]);

    await tester.pumpWidget(const MaterialApp(home: MyProductsScreen()));
    await tester.pump();

    expect(find.text('Test apples'), findsWidgets);
    expect(find.text('Draft item'), findsWidgets);
    expect(find.text('Out of stock item'), findsWidgets);
    expect(find.text('Active'), findsWidgets);
    expect(find.text('Draft'), findsWidgets);
    expect(find.text('Out of Stock'), findsWidgets);
    expect(find.text('Total sold'), findsWidgets);
    expect(find.text('0 sold'), findsWidgets);

    // The draft row's menu offers a Publish action.
    await tester.tap(
      find.byKey(const ValueKey<String>('my-product-menu-101')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey<String>('my-product-publish-101')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home only shows active products', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    ProductStore.instance.replaceAll(<Product>[
      product('1', 'Apples', ProductStatus.active),
      product('2', 'Draft item', ProductStatus.draft),
      product('3', 'Out of stock item', ProductStatus.outOfStock, quantity: 0),
    ]);

    await tester.pumpWidget(const MaterialApp(home: SellerHomeScreen()));
    await tester.pump();
    // Active Orders schedules a one-shot arrival animation; let it fire so the
    // screen can be disposed without a pending timer.
    await tester.pump(const Duration(seconds: 3));

    expect(find.text('Apples'), findsOneWidget);
    expect(find.text('Draft item'), findsNothing);
    expect(find.text('Out of stock item'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
