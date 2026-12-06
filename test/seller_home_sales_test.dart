import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/currency.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/data/wallet_store.dart';
import 'package:seller_app/screens/seller_home_screen.dart';
import 'package:seller_app/services/geo_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Seller_033: the Sales Overview card must not show demo figures. Home and
/// Profile share [WalletStore], so the dashboard card now renders the same
/// ledger-backed earnings and order counts as the Profile balance card.
///
/// The breakdown helpers themselves ([OrderStore.dashboardCounts]) are still
/// covered here, including statuses that are neither complete nor in progress.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Order makeOrder(String orderId, OrderStatus status) => Order(
    id: orderId.hashCode,
    orderId: orderId,
    buyerId: 'buyer-$orderId',
    sellerId: 'seller-1',
    totalAmount: 100,
    deliveryCharges: 0,
    status: status,
    pickupType: PickupType.buyerPickup,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
    OrderStore.instance.setLoading(false);
    OrderStore.instance.setLoadError(null);
    WalletStore.instance.reset();
    WalletStore.instance.period = WalletPeriod.month;
  });

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: SellerHomeScreen()));
    // The dashboard has decorative animation controllers; one frame is enough
    // to build the derived counts without waiting for indefinite settling.
    await tester.pump();
  }

  test('every status is counted in exactly one dashboard group', () async {
    await OrderStore.instance.setOrders(<Order>[
      makeOrder('#S001', OrderStatus.pending),
      makeOrder('#S002', OrderStatus.accepted),
      makeOrder('#S003', OrderStatus.confirmed),
      makeOrder('#S004', OrderStatus.delivered),
      makeOrder('#S005', OrderStatus.rejected),
      makeOrder('#S006', OrderStatus.cancelled),
    ]);

    final OrderCounts counts = OrderStore.instance.dashboardCounts;
    expect(counts.total, 6);
    expect(counts.complete, 1);
    expect(counts.progress, 3);
    expect(counts.other, 2);
    expect(counts.grouped, counts.total);
    expect(counts.isConsistent, isTrue);

    // BUG-001 numbers are unchanged by the new breakdown.
    expect(OrderStore.instance.acceptedOrdersCount, 1);
    expect(OrderStore.instance.newOrdersCount, 1);
  });

  test(
    'status transitions move counts and notify dashboard listeners',
    () async {
      await OrderStore.instance.setOrders(<Order>[
        makeOrder('#S100', OrderStatus.pending),
      ]);
      expect(OrderStore.instance.dashboardCounts.progress, 1);

      int notifications = 0;
      void listener() => notifications++;
      OrderStore.instance.addListener(listener);
      addTearDown(() => OrderStore.instance.removeListener(listener));

      await OrderStore.instance.markOrder('#S100', OrderStatus.delivered);
      expect(OrderStore.instance.dashboardCounts.complete, 1);
      expect(OrderStore.instance.dashboardCounts.progress, 0);

      await OrderStore.instance.markOrder('#S100', OrderStatus.cancelled);
      expect(OrderStore.instance.dashboardCounts.other, 1);
      expect(OrderStore.instance.dashboardCounts.complete, 0);
      expect(notifications, greaterThanOrEqualTo(2));
    },
  );

  test('feed and loaded orders for the same id are counted once', () async {
    await OrderStore.instance.setOrders(<Order>[
      makeOrder('#S200', OrderStatus.pending),
    ]);
    OrderStore.instance.setFeed(<OrderSummary>[
      const OrderSummary(orderId: '#S200', status: OrderStatus.accepted),
      const OrderSummary(orderId: '#S201', status: OrderStatus.delivered),
    ]);

    final OrderCounts counts = OrderStore.instance.dashboardCounts;
    expect(counts.total, 2);
    expect(counts.progress, 1);
    expect(counts.complete, 1);
    expect(counts.other, 0);
  });

  testWidgets('empty ledger shows real zeros, not the old demo numbers', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester);

    final String countryCode = GeoService.instance.countryCode ?? 'IN';
    expect(find.text('Total sales this month'), findsOneWidget);
    expect(
      find.text(formatCurrency(0, countryCode: countryCode)),
      findsOneWidget,
    );
    expect(find.text('0% completed'), findsOneWidget);

    // The demo snapshots that used to be hardcoded in the card are gone.
    expect(find.text('\u20B96,200'), findsNothing);
    expect(find.text('\u20B923,850'), findsNothing);
    expect(find.text('\u20B91,43,820'), findsNothing);
    expect(find.text('148'), findsNothing);
    expect(find.text('138'), findsNothing);
  });

  testWidgets('Active Orders opens the matching active order filter', (
    WidgetTester tester,
  ) async {
    await OrderStore.instance.setOrders(<Order>[
      makeOrder('#ACTIVE', OrderStatus.accepted),
      makeOrder('#CONFIRMED', OrderStatus.confirmed),
      makeOrder('#PENDING', OrderStatus.pending),
    ]);
    await pumpHome(tester);

    expect(find.text('2 active orders'), findsOneWidget);
    expect(find.text('1 new order'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('home-active-orders-cta')),
    );
    await tester.pumpAndSettle();

    expect(find.text('#ACTIVE'), findsOneWidget);
    expect(find.text('#CONFIRMED'), findsOneWidget);
    expect(find.text('#PENDING'), findsNothing);
  });

  testWidgets('unavailable live orders never substitute local sample rows', (
    WidgetTester tester,
  ) async {
    OrderStore.instance.setLoadError('Could not refresh orders.');
    await pumpHome(tester);

    expect(find.text('View orders'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('home-active-orders-cta')),
    );
    await tester.pumpAndSettle();

    expect(OrderStore.instance.sampleMode, isFalse);
    expect(find.text('#NX4582'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('Active Orders headline fits a narrow phone layout', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await OrderStore.instance.setOrders(
      List<Order>.generate(
        120,
        (int index) => makeOrder('#ACTIVE$index', OrderStatus.accepted),
      ),
    );

    await tester.pumpWidget(const MaterialApp(home: SellerHomeScreen()));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>('home-active-order-count')),
      findsOneWidget,
    );
  });

  testWidgets('period selector drives the shared WalletStore period', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester);
    expect(WalletStore.instance.period, WalletPeriod.month);

    final Finder weekly = find.text('Weekly');
    await tester.ensureVisible(weekly);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(weekly);
    await tester.pump(const Duration(milliseconds: 300));
    expect(WalletStore.instance.period, WalletPeriod.week);
    expect(find.text('Total sales this week'), findsOneWidget);

    final Finder yearly = find.text('Yearly');
    await tester.ensureVisible(yearly);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(yearly);
    await tester.pump(const Duration(milliseconds: 300));
    expect(WalletStore.instance.period, WalletPeriod.year);
    expect(find.text('Total sales this year'), findsOneWidget);
  });
}
