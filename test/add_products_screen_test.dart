import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/product_store.dart';
import 'package:seller_app/screens/add_products_screen.dart';
import 'package:seller_app/widgets/artboard.dart';

const List<int> _kTestPngBytes = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];

ProductPhoto _testPhoto(int i) => ProductPhoto(
  bytes: Uint8List.fromList(_kTestPngBytes),
  filename: 'photo_$i.png',
);

void main() {
  setUp(ProductStore.instance.clear);

  testWidgets('BUG-030: enforces 5-photo limit and warns when more are picked', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 917);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    int? receivedRemainingLimit;
    await tester.pumpWidget(
      MaterialApp(
        home: AddProductsScreen(
          multiPhotoPicker: (int remaining) async {
            receivedRemainingLimit = remaining;
            return List<ProductPhoto>.generate(8, _testPhoto);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('add-photo')));
    await tester.pumpAndSettle();

    expect(receivedRemainingLimit, 5);
    expect(find.text('5/5'), findsOneWidget);
    expect(find.text('You can add up to 5 photos.'), findsOneWidget);
  });

  testWidgets('BUG-031: blocks publishing without at least one photo', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 917);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    bool saverCalled = false;
    List<ProductPhoto> savedPhotos = const <ProductPhoto>[];

    await tester.pumpWidget(
      MaterialApp(
        home: AddProductsScreen(
          photoPicker: () async => _testPhoto(0),
          productSaver: (ProductDraft draft, List<ProductPhoto> photos) async {
            saverCalled = true;
            savedPhotos = photos;
            return Product(
              id: 'p-1',
              userId: '',
              name: draft.name,
              category: draft.category,
              price: draft.price,
              unit: draft.unit,
              quantity: draft.quantity,
              description: draft.description,
              status: draft.status,
              photos: photos,
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('product-name')),
      'Fresh Tomatoes',
    );
    await tester.enterText(find.byKey(const ValueKey('product-price')), '48');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('add-product-continue')));
    await tester.pumpAndSettle();

    expect(saverCalled, isFalse);
    expect(
      find.text('Please add at least one product photo.'),
      findsOneWidget,
    );

    // Adding a photo alone still requires at least one delivery method for Active.
    await tester.tap(find.byKey(const ValueKey('add-photo')));
    await tester.pumpAndSettle();
    expect(find.text('1/5'), findsOneWidget);

    await tester.ensureVisible(find.byType(Switch).first);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('add-product-continue')));
    await tester.pumpAndSettle();

    expect(saverCalled, isTrue);
    expect(savedPhotos, hasLength(1));
  });

  testWidgets(
    'BUG-032: blocks saving an active product with both delivery methods off',
    (tester) async {
      tester.view.physicalSize = const Size(412, 917);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      bool saverCalled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: AddProductsScreen(
            photoPicker: () async => _testPhoto(0),
            productSaver: (ProductDraft draft, List<ProductPhoto> photos) async {
              saverCalled = true;
              return Product(
                id: 'p-1',
                userId: '',
                name: draft.name,
                category: draft.category,
                price: draft.price,
                unit: draft.unit,
                quantity: draft.quantity,
                description: draft.description,
                status: draft.status,
                photos: photos,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('add-photo')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('product-name')),
        'Fresh Tomatoes',
      );
      await tester.enterText(find.byKey(const ValueKey('product-price')), '48');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('add-product-continue')));
      await tester.pumpAndSettle();

      expect(saverCalled, isFalse);
      expect(
        find.text('Please enable at least one delivery method.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'BUG-033 & BUG-035: step indicator matches first incomplete section and removes bottom gap',
    (tester) async {
      tester.view.physicalSize = const Size(412, 917);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: AddProductsScreen(photoPicker: () async => _testPhoto(0)),
        ),
      );
      await tester.pumpAndSettle();

      // Filling name and price without photos keeps the step at Step 1 (Product Photos).
      await tester.enterText(
        find.byKey(const ValueKey('product-name')),
        'test',
      );
      await tester.enterText(find.byKey(const ValueKey('product-price')), '48');
      await tester.pumpAndSettle();

      expect(find.text('Step 1 of 5'), findsOneWidget);
      expect(find.textContaining('Product Photos'), findsWidgets);
      expect(find.text('Step 3 of 5'), findsNothing);

      // Adding a photo moves sequentially to Step 4 (since name + price are filled).
      await tester.tap(find.byKey(const ValueKey('add-photo')));
      await tester.pumpAndSettle();
      expect(find.text('Step 4 of 5'), findsOneWidget);
      expect(find.textContaining('Product Description'), findsOneWidget);

      // Artboard height ends shortly after the Delivery Options section.
      final Artboard artboard = tester.widget<Artboard>(find.byType(Artboard));
      expect(artboard.designHeight, lessThanOrEqualTo(1770));
    },
  );

  testWidgets('BUG-037: delivery options use a single Switch control', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 917);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(home: AddProductsScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Switch), findsNWidgets(2));
    expect(find.byType(Checkbox), findsNothing);
    expect(find.byIcon(Icons.check), findsNothing);
  });

  testWidgets(
    'BUG-043: shows upload progress and blocks repeat taps on Continue',
    (tester) async {
      tester.view.physicalSize = const Size(412, 917);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      int saveCalls = 0;
      final Completer<Product> completer = Completer<Product>();

      await tester.pumpWidget(
        MaterialApp(
          home: AddProductsScreen(
            photoPicker: () async => _testPhoto(0),
            productSaver: (ProductDraft draft, List<ProductPhoto> photos) {
              saveCalls++;
              return completer.future;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('add-photo')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('product-name')),
        'Fresh Tomatoes',
      );
      await tester.enterText(find.byKey(const ValueKey('product-price')), '48');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byType(Switch).first);
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('add-product-continue')));
      await tester.pump();

      expect(saveCalls, 1);
      expect(
        find.byKey(const ValueKey('add-product-continue-spinner')),
        findsOneWidget,
      );
      expect(find.text('Uploading photos...'), findsOneWidget);

      // Repeat taps while upload is active are blocked.
      await tester.tap(find.byKey(const ValueKey('add-product-continue')));
      await tester.pump();
      expect(saveCalls, 1);

      completer.complete(
        Product(
          id: 'p-1',
          userId: '',
          name: 'Fresh Tomatoes',
          category: 'Vegetables',
          price: 48,
          unit: 'kg',
          quantity: 50,
          description: '',
          status: ProductStatus.active,
          photos: <ProductPhoto>[_testPhoto(0)],
        ),
      );
      await tester.pumpAndSettle();
    },
  );

  testWidgets('BUG-037: delivery options use a single Switch control', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 917);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(home: AddProductsScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Switch), findsNWidgets(2));
    expect(find.byType(Checkbox), findsNothing);
    expect(find.byIcon(Icons.check), findsNothing);
  });

  testWidgets(
    'BUG-043: shows upload progress and blocks repeat taps on Continue',
    (tester) async {
      tester.view.physicalSize = const Size(412, 917);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      int saveCalls = 0;
      final Completer<Product> completer = Completer<Product>();

      await tester.pumpWidget(
        MaterialApp(
          home: AddProductsScreen(
            photoPicker: () async => _testPhoto(0),
            productSaver: (ProductDraft draft, List<ProductPhoto> photos) {
              saveCalls++;
              return completer.future;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('add-photo')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('product-name')),
        'Fresh Tomatoes',
      );
      await tester.enterText(find.byKey(const ValueKey('product-price')), '48');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('add-product-continue')));
      await tester.pump();

      expect(saveCalls, 1);
      expect(
        find.byKey(const ValueKey('add-product-continue-spinner')),
        findsOneWidget,
      );
      expect(find.text('Uploading photos...'), findsOneWidget);

      // Repeat taps while upload is active are blocked.
      await tester.tap(find.byKey(const ValueKey('add-product-continue')));
      await tester.pump();
      expect(saveCalls, 1);

      completer.complete(
        Product(
          id: 'p-1',
          userId: '',
          name: 'Fresh Tomatoes',
          category: 'Vegetables',
          price: 48,
          unit: 'kg',
          quantity: 50,
          description: '',
          status: ProductStatus.active,
          photos: <ProductPhoto>[_testPhoto(0)],
        ),
      );
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'BUG-034: Continue button stays clear above BottomNavBar + FAB and form scroll',
    (tester) async {
      tester.view.physicalSize = const Size(412, 917);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const MaterialApp(home: AddProductsScreen()),
      );
      await tester.pumpAndSettle();

      final Rect continueRect = tester.getRect(
        find.byKey(const ValueKey('add-product-continue')),
      );
      final Rect fabIconRect = tester.getRect(find.byIcon(Icons.add));

      expect(continueRect.bottom, lessThan(fabIconRect.top));
    },
  );
}
