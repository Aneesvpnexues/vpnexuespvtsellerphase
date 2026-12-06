import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/screens/order_details_screen.dart';
import 'package:seller_app/services/buyer_contact_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// BUG-013 / BUG-014: buyer details must belong to the selected order and
/// Call / Message must hand that order's validated number to an external app.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Order makeOrder(
    String orderId, {
    required String buyerName,
    required String buyerLocation,
    required String buyerPhone,
  }) {
    return Order(
      id: orderId.hashCode,
      orderId: orderId,
      buyerId: 'buyer-$orderId',
      sellerId: 'seller-1',
      totalAmount: 100,
      deliveryCharges: 0,
      status: OrderStatus.pending,
      pickupType: PickupType.delivery,
      buyerName: buyerName,
      buyerLocation: buyerLocation,
      buyerPhone: buyerPhone,
      items: <OrderItem>[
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
    );
  }

  Future<void> pumpDetails(WidgetTester tester, String orderId) async {
    // Tall viewport so the whole artboard and its buttons are laid out.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: OrderDetailsScreen(orderId: orderId)),
    );
    await tester.pumpAndSettle();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
    await OrderStore.instance.setOrders(<Order>[
      makeOrder(
        '#ON7001',
        buyerName: 'Annapoorna Mess',
        buyerLocation: 'Trichy, Tamil Nadu',
        buyerPhone: '+91 90031 22448',
      ),
      makeOrder(
        '#ON7002',
        buyerName: 'Akash Stores',
        buyerLocation: 'Salem, Tamil Nadu',
        buyerPhone: '+91 98765 43210',
      ),
    ]);
  });

  tearDown(() {
    BuyerContactLauncher.debugLauncher = null;
    BuyerContactLauncher.clearError();
  });

  testWidgets('switching orders switches buyer name, phone and location', (
    WidgetTester tester,
  ) async {
    await pumpDetails(tester, '#ON7001');
    expect(find.text('Annapoorna Mess'), findsOneWidget);
    expect(find.text('Trichy, Tamil Nadu'), findsOneWidget);
    expect(find.text('+91 90031 22448'), findsOneWidget);
    expect(find.text('Akash Stores'), findsNothing);

    await pumpDetails(tester, '#ON7002');
    expect(find.text('Akash Stores'), findsOneWidget);
    expect(find.text('Salem, Tamil Nadu'), findsOneWidget);
    expect(find.text('+91 98765 43210'), findsOneWidget);
    expect(find.text('Annapoorna Mess'), findsNothing);
  });

  testWidgets('an unknown order never borrows another buyer', (
    WidgetTester tester,
  ) async {
    await pumpDetails(tester, '#ON7999');

    expect(find.text('Akash Stores'), findsNothing);
    expect(find.text('+91 12345 67890'), findsNothing);
    expect(find.text('Order not found'), findsOneWidget);
    expect(
      find.text('This order is not available for this seller.'),
      findsOneWidget,
    );
  });

  testWidgets('Call opens a tel link and Message an sms link for the buyer', (
    WidgetTester tester,
  ) async {
    final List<Uri> launched = <Uri>[];
    BuyerContactLauncher.debugLauncher = (Uri uri) async {
      launched.add(uri);
      return true;
    };

    await pumpDetails(tester, '#ON7001');
    await tester.tap(find.byKey(const Key('buyer-call-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('buyer-message-button')));
    await tester.pumpAndSettle();

    expect(launched, hasLength(2));
    expect(launched.first.scheme, 'tel');
    expect(launched.first.path, '+919003122448');
    expect(launched.last.scheme, 'sms');
    expect(launched.last.path, '+919003122448');
    expect(BuyerContactLauncher.lastError.value, isNull);
  });

  testWidgets('contact launch failures are reported immediately', (
    WidgetTester tester,
  ) async {
    BuyerContactLauncher.debugLauncher = (Uri uri) async => false;

    await pumpDetails(tester, '#ON7001');
    await tester.tap(find.byKey(const Key('buyer-call-button')));
    await tester.pumpAndSettle();
    expect(find.text('Could not open the phone app.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('buyer-message-button')));
    await tester.pumpAndSettle();
    expect(find.text('Could not open the messaging app.'), findsOneWidget);
  });

  test('missing or malformed buyer phones are rejected before launching', () {
    expect(BuyerContactLauncher.normalizePhone(null), isNull);
    expect(BuyerContactLauncher.normalizePhone(''), isNull);
    expect(BuyerContactLauncher.normalizePhone('call me'), isNull);
    expect(BuyerContactLauncher.normalizePhone('123'), isNull);
    expect(
      BuyerContactLauncher.normalizePhone('+91 90031 22448'),
      '+919003122448',
    );
    expect(BuyerContactLauncher.normalizePhone('(90031) 224-48'), '9003122448');
  });

  test('an unavailable messaging app is reported to the caller', () async {
    final List<Uri> attempted = <Uri>[];
    BuyerContactLauncher.debugLauncher = (Uri uri) async {
      attempted.add(uri);
      return false;
    };

    final bool launched = await BuyerContactLauncher.open(
      Uri(scheme: 'sms', path: '+919003122448'),
    );

    expect(launched, isFalse);
    expect(attempted, hasLength(1));
    expect(attempted.single.scheme, 'sms');
    expect(attempted.single.path, '+919003122448');
  });

  test('a launcher exception is surfaced to the caller', () async {
    BuyerContactLauncher.debugLauncher = (Uri uri) async =>
        throw StateError('no external app');

    expect(
      BuyerContactLauncher.open(Uri(scheme: 'tel', path: '+919003122448')),
      throwsA(isA<StateError>()),
    );
  });
}
