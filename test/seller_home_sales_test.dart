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

  Order makeOrder(
    String orderId,
    OrderStatus status, {
    DateTime? createdAt,
  }) => Order(
    id: orderId.hashCode,
    orderId: orderId,
    buyerId: 'buyer-$orderId',
    sellerId: 'seller-1',
    totalAmount: 100,
    deliveryCharges: 0,
    status: status,
    pickupType: PickupType.buyerPickup,
    createdAt: createdAt,
    items: <OrderItem>[
      OrderItem(
        id: 1,
        orderId: orderId.hashCode,
        productId: 1,
        quantity: 1,
        unit: 'kg',
        rate: 100,
        totalPrice: 100,
        productName: 'Tomatoes',
      ),
    ],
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
    // The dashboard has decorative animation controllers, so do not settle
    // indefinitely; build one frame then let its one-shot arrival timer fire.
    await tester.pump();
    // Active Orders schedules a short arrival animation. Let that one-shot
    // timer run so this focused sales suite can dispose the screen cleanly.
    await tester.pump(const Duration(seconds: 3));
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
    expect(OrderStore.instance.activeOrdersCount, 1);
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
    expect(find.text('0% vs last month'), findsOneWidget);

    // The demo snapshots that used to be hardcoded in the card are gone.
    expect(find.text('\u20B96,200'), findsNothing);
    expect(find.text('\u20B923,850'), findsNothing);
    expect(find.text('\u20B91,43,820'), findsNothing);
    expect(find.text('148'), findsNothing);
    expect(find.text('138'), findsNothing);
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

  testWidgets('monthly and yearly sales comparisons name their actual period', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester);

    expect(find.text('0% vs last month'), findsOneWidget);

    final Finder yearly = find.text('Yearly');
    await tester.ensureVisible(yearly);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(yearly);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('0% vs last year'), findsOneWidget);
    expect(find.text('0% vs last week'), findsNothing);
  });

  testWidgets('terminal non-sales statuses are represented in the breakdown', (
    WidgetTester tester,
  ) async {
    final DateTime now = DateTime.now();
    await OrderStore.instance.setOrders(<Order>[
      makeOrder('#S301', OrderStatus.delivered, createdAt: now),
      makeOrder('#S302', OrderStatus.pending, createdAt: now),
      makeOrder('#S303', OrderStatus.cancelled, createdAt: now),
    ]);

    await pumpHome(tester);

    expect(find.text('Orders · 1 Other'), findsOneWidget);
    expect(OrderStore.instance.dashboardCountsForPeriod(WalletPeriod.month).grouped, 3);
  });
}
