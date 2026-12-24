import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/screens/my_orders_screen.dart';
import 'package:seller_app/screens/order_details_screen.dart';
import 'package:seller_app/services/app_environment.dart';
import 'package:seller_app/services/buyer_contact_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The "Test order" shortcut (ported from the `roshanth` branch) must create
/// a local delivery order and open its details, so the seller → delivery
/// partner flow — including the Buyer Details Call/Message hand-offs — can
/// be exercised without a buyer-created order in the shared database.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    AppEnvironment.debugForceTestOrderButton = true;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
    await OrderStore.instance.setOrders(<Order>[
      Order(
        id: 1,
        orderId: '#ON7001',
        buyerId: 'buyer-1',
        sellerId: 'seller-1',
        totalAmount: 100,
        deliveryCharges: 0,
        status: OrderStatus.pending,
        pickupType: PickupType.delivery,
        buyerName: 'Annapoorna Mess',
        buyerLocation: 'Trichy, Tamil Nadu',
        buyerPhone: '+91 90031 22448',
        items: const <OrderItem>[
          OrderItem(
            id: 1,
            orderId: 1,
            productId: 1,
            quantity: 2,
            unit: 'kg',
            rate: 10,
            totalPrice: 20,
            productName: 'Tomatoes',
          ),
        ],
      ),
    ]);
  });

  tearDown(() {
    AppEnvironment.debugForceTestOrderButton = null;
    BuyerContactLauncher.debugLauncher = null;
    BuyerContactLauncher.clearError();
  });

  testWidgets('Test order button creates a local order and opens it', (
    WidgetTester tester,
  ) async {
    // Tall viewport so the whole artboard and its buttons are laid out.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final List<Uri> launched = <Uri>[];
    BuyerContactLauncher.debugLauncher = (Uri uri) async {
      launched.add(uri);
      return true;
    };

    await tester.pumpWidget(const MaterialApp(home: MyOrdersScreen()));
    await tester.pumpAndSettle();

    final Finder createButton = find.byKey(
      const ValueKey<String>('create-test-order-button'),
    );
    expect(createButton, findsOneWidget);
    expect(find.text('Test order'), findsOneWidget);

    await tester.tap(createButton);
    await tester.pumpAndSettle();

    // The created order is stored locally with the test buyer + coordinates.
    final List<Order> testOrders = <Order>[
      for (final Order order in OrderStore.instance.orders)
        if (order.orderId.startsWith('#NXT')) order,
    ];
    expect(testOrders, hasLength(1));
    final Order created = testOrders.single;
    expect(created.buyerName, 'Test Customer');
    expect(created.buyerLocation, 'Anna Nagar, Chennai');
    expect(created.buyerPhone, '+919876543210');
    expect(created.pickupType, PickupType.delivery);
    expect(created.status, OrderStatus.pending);
    expect(created.hasDeliveryCoordinates, isTrue);
    expect(created.items.single.productName, 'Sample Tomatoes');

    // Its details open immediately, buyer card included.
    expect(find.byType(OrderDetailsScreen), findsOneWidget);
    expect(find.text('Test Customer'), findsOneWidget);
    expect(find.text('Anna Nagar, Chennai'), findsOneWidget);

    // BUG-010/011: Call and Message hand this order's number to tel:/sms:.
    await tester.tap(find.byKey(const Key('buyer-call-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('buyer-message-button')));
    await tester.pumpAndSettle();
    expect(launched.map((Uri uri) => uri.toString()), <String>[
      'tel:+919876543210',
      'sms:+919876543210',
    ]);
  });
}
