import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/data/sales_store.dart';
import 'package:seller_app/data/seller_order_repository.dart';
import 'package:seller_app/data/session_store.dart';
import 'package:seller_app/screens/order_confirmation_screen.dart';
import 'package:seller_app/screens/order_details_screen.dart';
import 'package:seller_app/theme/app_colors.dart';
import 'package:seller_app/widgets/app_navigation.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    final FontLoader roboto = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Roboto-Medium.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Roboto-Bold.ttf'));
    await roboto.load();

    final FontLoader inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Inter-Medium.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Inter-SemiBold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Inter-Bold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Inter-ExtraBold.ttf'));
    await inter.load();

    final FontLoader icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
}

Future<void> pumpConfirmation(
  WidgetTester tester, {
  Order? order,
  String? orderId,
}) async {
  tester.view.physicalSize = const Size(412, 868);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: OrderConfirmationScreen(orderId: orderId ?? '', order: order),
    ),
  );
  await tester.pumpAndSettle();
}

/// The Zeplin 259 design-copy order (Akash Stores / #NX4582 / 3 items /
/// ₹2,840), passed explicitly. The screen must never invent these values
/// on its own (BUG-013) — they only appear when a caller supplies them.
Order designSampleOrder() => const Order(
  id: 4582,
  orderId: '#NX4582',
  buyerId: 'buyer-akash',
  sellerId: 'seller-1',
  totalAmount: 2840,
  deliveryCharges: 0,
  status: OrderStatus.delivered,
  pickupType: PickupType.buyerPickup,
  buyerName: 'Akash Stores',
  items: <OrderItem>[
    OrderItem(
      id: 1,
      orderId: 4582,
      productId: 1,
      quantity: 1,
      unit: 'kg',
      rate: 1000,
      totalPrice: 1000,
      productName: 'Tomatoes',
    ),
    OrderItem(
      id: 2,
      orderId: 4582,
      productId: 2,
      quantity: 1,
      unit: 'kg',
      rate: 1000,
      totalPrice: 1000,
      productName: 'Chillies',
    ),
    OrderItem(
      id: 3,
      orderId: 4582,
      productId: 3,
      quantity: 1,
      unit: 'kg',
      rate: 840,
      totalPrice: 840,
      productName: 'Carrots',
    ),
  ],
);

/// A non-sample completed order: Annapoorna Mess, #ON7003, two lines
/// totalling ₹300 including delivery charges.
Order order7003({
  OrderStatus status = OrderStatus.delivered,
  PickupType pickupType = PickupType.buyerPickup,
}) => Order(
  id: 7003,
  orderId: '#ON7003',
  buyerId: 'buyer-7003',
  sellerId: 'seller-1',
  totalAmount: 0,
  deliveryCharges: 25,
  status: status,
  pickupType: pickupType,
  buyerName: 'Annapoorna Mess',
  items: const <OrderItem>[
    OrderItem(
      id: 1,
      orderId: 7003,
      productId: 1,
      quantity: 2,
      unit: 'kg',
      rate: 100,
      totalPrice: 200,
      productName: 'Tomatoes',
    ),
    OrderItem(
      id: 2,
      orderId: 7003,
      productId: 2,
      quantity: 1,
      unit: 'kg',
      rate: 75,
      totalPrice: 75,
      productName: 'Chillies',
    ),
  ],
);

/// An order whose lines were not loaded by the backend row: only the
/// stored totals (₹1,000 + ₹50 delivery) describe what was paid.
Order emptyItemsOrder() => const Order(
  id: 8001,
  orderId: '#ON8001',
  buyerId: 'buyer-8001',
  sellerId: 'seller-1',
  totalAmount: 1000,
  deliveryCharges: 50,
  status: OrderStatus.delivered,
  pickupType: PickupType.delivery,
  buyerName: 'Hotel Green Leaf',
  items: <OrderItem>[],
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    OrderStore.instance.exitSampleMode();
    SessionStore.instance.startSession(
      phone: '9876543210',
      userName: 'Test Seller',
      method: 'login',
    );
  });

  testWidgets('renders the 259 order confirmation content', (tester) async {
    await pumpConfirmation(tester, order: designSampleOrder());

    expect(find.text('Order Details'), findsOneWidget);
    expect(find.text('Buyer Pickup'), findsOneWidget);
    expect(find.text('Delivery'), findsOneWidget);
    expect(find.text('Order completed'), findsOneWidget);
    expect(find.text('Akash Stores collected the order.'), findsOneWidget);
    expect(
      find.text('Order #NX4582 \u00B7 3 items', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Added to your wallet'), findsOneWidget);
    expect(find.text('\u20B92,840'), findsOneWidget);
    expect(find.text('Back to orders'), findsOneWidget);
  });

  testWidgets('layout matches the 412x917 design geometry', (tester) async {
    await _loadFonts(tester);
    await pumpConfirmation(tester, order: designSampleOrder());

    final origin = tester.getTopLeft(find.byType(MaterialApp));
    Rect rectOf(Finder finder) =>
        tester.getRect(finder).translate(-origin.dx, -origin.dy);

    expect(rectOf(find.text('Order Details')).left, closeTo(80, 4));
    expect(rectOf(find.text('Order Details')).top, closeTo(28, 3));
    expect(rectOf(find.text('Buyer Pickup')).left, closeTo(78, 3));
    expect(rectOf(find.text('Buyer Pickup')).top, closeTo(83.5, 3));
    expect(rectOf(find.text('Delivery')).left, closeTo(262, 3));
    expect(rectOf(find.text('Delivery')).top, closeTo(83.5, 3));

    final Rect completed = rectOf(find.text('Order completed'));
    expect(completed.center.dx, closeTo(206, 2));
    expect(completed.top, closeTo(331, 3));

    expect(
      rectOf(find.text('Akash Stores collected the order.')).top,
      closeTo(374, 3),
    );
    expect(rectOf(find.text('Added to your wallet')).left, closeTo(98, 2));
    expect(rectOf(find.text('\u20B92,840')).left, closeTo(98, 2));
    expect(rectOf(find.text('\u20B92,840')).top, closeTo(462.5, 3));

    final Rect back = rectOf(find.text('Back to orders'));
    expect(back.center.dx, closeTo(206, 2));
    expect(back.center.dy, closeTo(812, 3));
  });

  testWidgets('back button returns to the My Orders tab', (tester) async {
    await pumpConfirmation(tester);

    await tester.tap(find.text('Back to orders'));
    await tester.pumpAndSettle();

    expect(find.text('My Orders'), findsOneWidget);
    expect(find.text('Order completed'), findsNothing);
  });

  testWidgets('confirmation keeps the completed order identity and totals', (
    tester,
  ) async {
    const Order order = Order(
      id: 7003,
      orderId: '#ON7003',
      buyerId: 'buyer-7003',
      sellerId: 'seller-1',
      totalAmount: 0,
      deliveryCharges: 25,
      status: OrderStatus.delivered,
      pickupType: PickupType.buyerPickup,
      buyerName: 'Annapoorna Mess',
      items: <OrderItem>[
        OrderItem(
          id: 1,
          orderId: 7003,
          productId: 1,
          quantity: 2,
          unit: 'kg',
          rate: 100,
          totalPrice: 200,
          productName: 'Tomatoes',
        ),
        OrderItem(
          id: 2,
          orderId: 7003,
          productId: 2,
          quantity: 1,
          unit: 'kg',
          rate: 75,
          totalPrice: 75,
          productName: 'Chillies',
        ),
      ],
    );

    await pumpConfirmation(tester, order: order);

    expect(find.text('Annapoorna Mess collected the order.'), findsOneWidget);
    expect(
      find.text('Order #ON7003 · 2 items', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('₹300'), findsOneWidget);
    expect(find.text('Akash Stores collected the order.'), findsNothing);
    expect(find.text('₹2,840'), findsNothing);
  });

  // BUG-013: without an order the screen must stay neutral instead of
  // inventing the Akash Stores / #NX4582 / 3 items / ₹2,840 design copy.
  testWidgets('no order fabricates no buyer, reference, count or amount', (
    tester,
  ) async {
    await pumpConfirmation(tester);

    expect(find.text('Order completed'), findsOneWidget);
    expect(find.text('Order collected.'), findsOneWidget);
    expect(find.text('Akash Stores collected the order.'), findsNothing);
    expect(find.textContaining('#NX'), findsNothing);
    expect(find.textContaining('items'), findsNothing);
    expect(find.text('\u20B92,840'), findsNothing);
    expect(find.text('\u2014'), findsOneWidget);
  });

  testWidgets('order id without an order shows only that id', (tester) async {
    await pumpConfirmation(tester, orderId: '#ON9999');

    expect(find.text('Order #ON9999', findRichText: true), findsOneWidget);
    expect(find.textContaining('items'), findsNothing);
    expect(find.text('Order collected.'), findsOneWidget);
    expect(find.text('\u20B92,840'), findsNothing);
  });

  // The backend status response carries no embedded items, so the wallet
  // credit must fall back to the stored totals like markDelivered does —
  // never the delivery charge alone.
  testWidgets('empty items credit the stored total plus delivery', (
    tester,
  ) async {
    await pumpConfirmation(tester, order: emptyItemsOrder());

    expect(find.text('Hotel Green Leaf collected the order.'), findsOneWidget);
    expect(find.text('Order #ON8001', findRichText: true), findsOneWidget);
    expect(find.textContaining('0 items'), findsNothing);
    expect(find.text('\u20B91,050'), findsOneWidget);
    expect(find.text('\u20B950'), findsNothing);
  });

  Finder activeSegmentPill(String label) => find.ancestor(
    of: find.text(label),
    matching: find.byWidgetPredicate((Widget widget) {
      if (widget is! Container) return false;
      final Decoration? decoration = widget.decoration;
      return decoration is BoxDecoration &&
          decoration.color == AppColors.orderDark;
    }),
  );

  testWidgets('segment tabs reflect a delivery order', (tester) async {
    await pumpConfirmation(
      tester,
      order: order7003(pickupType: PickupType.delivery),
    );

    expect(activeSegmentPill('Delivery'), findsOneWidget);
    expect(activeSegmentPill('Buyer Pickup'), findsNothing);
  });

  // The back button must stamp the order's own id (from [order]), never
  // the constructor default.
  testWidgets('back button delivers the order\'s own id', (tester) async {
    // Sample mode keeps completion local-only: a real-store completion
    // awaits a SharedPreferences write that cannot finish inside the
    // fake-async test zone.
    OrderStore.instance.enterSampleMode(<Order>[
      order7003(status: OrderStatus.confirmed),
    ]);

    await pumpConfirmation(
      tester,
      order: order7003(status: OrderStatus.confirmed),
    );
    await tester.tap(find.text('Back to orders'));
    await tester.pumpAndSettle();

    expect(OrderStore.instance.statusOf('#ON7003'), OrderStatus.delivered);
    expect(OrderStore.instance.deliveredAtOf('#ON7003'), isNotNull);
    expect(find.text('My Orders'), findsOneWidget);
  });

  // End to end (BUG-013): completing a confirmed order from Order Details
  // lands on a confirmation naming that order — buyer, id, item count,
  // wallet amount and fulfilment segment all its own.
  testWidgets('completing via Order Details shows the selected order', (
    tester,
  ) async {
    // Sample mode keeps completion local-only (see the back-button test).
    OrderStore.instance.enterSampleMode(<Order>[
      order7003(status: OrderStatus.confirmed, pickupType: PickupType.delivery),
    ]);

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(home: OrderDetailsScreen(orderId: '#ON7003')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Slide to complete order'), findsOneWidget);
    await tester.tap(find.text('Slide to complete order'));
    await tester.pumpAndSettle();

    expect(find.text('Annapoorna Mess collected the order.'), findsOneWidget);
    expect(
      find.text('Order #ON7003 \u00B7 2 items', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('\u20B9300'), findsOneWidget);
    expect(find.text('Akash Stores collected the order.'), findsNothing);
    expect(find.text('\u20B92,840'), findsNothing);
    expect(activeSegmentPill('Delivery'), findsOneWidget);
    expect(activeSegmentPill('Buyer Pickup'), findsNothing);
    expect(OrderStore.instance.statusOf('#ON7003'), OrderStatus.delivered);
  });

  // SalesStore dedupes by order id: seeding the order's own id proves the
  // navigation attributes the sale to the order, not the passed id.
  testWidgets('goToOrderConfirmation records the sale under the order id', (
    tester,
  ) async {
    SalesStore.instance.clear();
    SalesStore.instance.recordSale(
      amount: 111,
      itemsCount: 1,
      orderId: '#ON7003',
      dateTime: DateTime.now(),
    );

    await pumpConfirmation(tester, order: order7003());
    final BuildContext context = tester.element(find.text('Order completed'));
    goToOrderConfirmation(
      context,
      orderId: '#OTHER9',
      order: order7003(),
      dateTime: DateTime.now(),
    );
    await tester.pumpAndSettle();

    expect(SalesStore.instance.orders, 1);
    expect(SalesStore.instance.totalSales, 111);
    expect(
      find.text('Order #ON7003 \u00B7 2 items', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('completion credits stored totals without items', (
    tester,
  ) async {
    SalesStore.instance.clear();
    OrderStore.instance.enterSampleMode(<Order>[emptyItemsOrder()]);
    addTearDown(OrderStore.instance.exitSampleMode);

    await SellerOrderRepository.instance.markDelivered('#ON8001');

    expect(SalesStore.instance.orders, 1);
    expect(SalesStore.instance.totalSales, 1050);
  });

  testWidgets('goToOrderConfirmation shows stored totals without items', (
    tester,
  ) async {
    SalesStore.instance.clear();

    await pumpConfirmation(tester, order: emptyItemsOrder());
    final BuildContext context = tester.element(find.text('Order completed'));
    goToOrderConfirmation(
      context,
      orderId: '#ON8001',
      order: emptyItemsOrder(),
      dateTime: DateTime.now(),
    );
    await tester.pumpAndSettle();

    // Sale credit is handled by delivery-completion/repository flows, not navigation.
    expect(find.text('\u20B91,050'), findsOneWidget);
  });

  testWidgets('golden: 259 order confirmation at 412x868', (tester) async {
    await _loadFonts(tester);
    await pumpConfirmation(tester, order: designSampleOrder());

    await expectLater(
      find.byType(OrderConfirmationScreen),
      matchesGoldenFile('goldens/order_confirmation_259.png'),
    );
  });
}
