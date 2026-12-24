import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/demo_orders.dart';

import 'package:seller_app/data/order_date_format.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/l10n/app_strings.dart';
import 'package:seller_app/screens/order_details_screen.dart';
import 'package:seller_app/screens/order_pickup_code_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
  });

  Future<void> pumpPickupCard(
    WidgetTester tester, {
    required String languageCode,
    required Size viewport,
  }) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final Order sample = DemoOrders.catalog.firstWhere(
      (Order order) => order.orderId == '#NX4582',
    );
    await OrderStore.instance.setOrders(<Order>[sample]);

    await tester.pumpWidget(
      AppStrings(
        languageCode: languageCode,
        child: MaterialApp(
          home: OrderPickupCodeScreen(orderId: sample.orderId, order: sample),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void expectDeliveryCardAligned(WidgetTester tester, Order sample) {
    final Finder title = find.byKey(const Key('delivery-details-title'));
    final Finder description = find.byKey(
      const Key('delivery-details-description'),
    );
    final Finder dateLabel = find.byKey(
      const Key('delivery-pickup-date-label'),
    );
    final Finder dateValue = find.byKey(
      const Key('delivery-pickup-date-value'),
    );
    final Finder detailsIcon = find.byKey(const Key('delivery-details-icon'));
    final Finder calendarIcon = find.byKey(
      const Key('delivery-pickup-date-icon'),
    );

    expect(title, findsOneWidget);
    expect(description, findsOneWidget);
    expect(dateLabel, findsOneWidget);
    expect(dateValue, findsOneWidget);
    expect(detailsIcon, findsOneWidget);
    expect(calendarIcon, findsOneWidget);

    final double titleLeft = tester.getTopLeft(title).dx;
    expect(
      tester.getTopLeft(description).dx,
      closeTo(titleLeft, 1),
      reason: 'Delivery Details description must share the heading edge',
    );
    expect(
      tester.getTopLeft(dateLabel).dx,
      closeTo(titleLeft, 1),
      reason: 'Expected Pickup Date must share the heading edge',
    );
    expect(
      tester.getTopLeft(dateValue).dx,
      closeTo(titleLeft, 1),
      reason: 'Pickup date must share the heading edge',
    );
    expect(
      tester.getCenter(calendarIcon).dx,
      closeTo(tester.getCenter(detailsIcon).dx, 1),
      reason: 'Delivery and calendar icons must share one center line',
    );

    final Text dateText = tester.widget<Text>(dateValue);
    expect(
      dateText.data,
      OrderDateFormat.formatDate(sample.expectedPickupDate!),
    );
    expect(tester.takeException(), isNull);
  }

  testWidgets(
    'pickup Delivery Details elements share one aligned text column',
    (WidgetTester tester) async {
      final Order sample = DemoOrders.catalog.firstWhere(
        (Order order) => order.orderId == '#NX4582',
      );

      await pumpPickupCard(
        tester,
        languageCode: 'en',
        viewport: const Size(412, 1098),
      );

      expectDeliveryCardAligned(tester, sample);
    },
  );

  testWidgets('pickup Delivery Details remains aligned on a 360-wide phone', (
    WidgetTester tester,
  ) async {
    final Order sample = DemoOrders.catalog.firstWhere(
      (Order order) => order.orderId == '#NX4582',
    );

    await pumpPickupCard(
      tester,
      languageCode: 'en',
      viewport: const Size(360, 800),
    );

    expectDeliveryCardAligned(tester, sample);
  });

  testWidgets('pickup Delivery Details stays aligned in Tamil', (
    WidgetTester tester,
  ) async {
    final Order sample = DemoOrders.catalog.firstWhere(
      (Order order) => order.orderId == '#NX4582',
    );

    await pumpPickupCard(
      tester,
      languageCode: 'ta',
      viewport: const Size(360, 800),
    );

    expectDeliveryCardAligned(tester, sample);
  });

  testWidgets('pickup Delivery Details stays aligned in Sinhala', (
    WidgetTester tester,
  ) async {
    final Order sample = DemoOrders.catalog.firstWhere(
      (Order order) => order.orderId == '#NX4582',
    );

    await pumpPickupCard(
      tester,
      languageCode: 'si',
      viewport: const Size(360, 800),
    );

    expectDeliveryCardAligned(tester, sample);
  });

  testWidgets('order details Delivery Details elements share one text column', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(412, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final Order sample = DemoOrders.catalog.firstWhere(
      (Order order) => order.orderId == '#NX4582',
    );
    await OrderStore.instance.setOrders(<Order>[sample]);

    await tester.pumpWidget(
      MaterialApp(home: OrderDetailsScreen(orderId: sample.orderId)),
    );
    await tester.pumpAndSettle();

    final Finder title = find.byKey(const Key('delivery-details-title'));
    final Finder modeTitle = find.byKey(const Key('delivery-mode-title'));
    final Finder description = find.byKey(
      const Key('delivery-details-description'),
    );
    final Finder dateLabel = find.byKey(
      const Key('delivery-pickup-date-label'),
    );
    final Finder dateValue = find.byKey(
      const Key('delivery-pickup-date-value'),
    );
    final Finder modeIcon = find.byKey(const Key('delivery-mode-icon'));
    final Finder calendarIcon = find.byKey(
      const Key('delivery-pickup-date-icon'),
    );

    expect(title, findsOneWidget);
    expect(modeTitle, findsOneWidget);
    expect(description, findsOneWidget);
    expect(dateLabel, findsOneWidget);
    expect(dateValue, findsOneWidget);
    expect(modeIcon, findsOneWidget);
    expect(calendarIcon, findsOneWidget);

    final double titleLeft = tester.getTopLeft(title).dx;
    expect(
      tester.getTopLeft(modeTitle).dx,
      closeTo(titleLeft, 1),
      reason: 'Buyer Pickup title must share the Delivery Details heading edge',
    );
    expect(
      tester.getTopLeft(description).dx,
      closeTo(titleLeft, 1),
      reason: 'Delivery description must share the heading edge',
    );
    expect(
      tester.getTopLeft(dateLabel).dx,
      closeTo(titleLeft, 1),
      reason: 'Expected Pickup Date must share the heading edge',
    );
    expect(
      tester.getTopLeft(dateValue).dx,
      closeTo(titleLeft, 1),
      reason: 'Pickup date must share the heading edge',
    );
    expect(
      tester.getCenter(calendarIcon).dx,
      closeTo(tester.getCenter(modeIcon).dx, 1),
      reason: 'Mode and calendar icons must share one center line',
    );
    expect(tester.takeException(), isNull);
  });
}
