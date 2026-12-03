import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/demo_orders.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/screens/my_orders_screen.dart';
import 'package:seller_app/widgets/page_header.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// BUG-019: Orders -> Order List must render exactly the same completion
/// date *and time* as the Order Details screen for completed orders.
///
/// Both screens read one timestamp from [OrderStore.displayTimestampFor] and
/// format it once with [DemoOrders.formatDateTime], which converts to the
/// device's local timezone exactly once. No hardcoded times, no double
/// UTC-to-local conversions.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Multiple completed orders, different completion times, mixed sources
  // (authoritative backend `delivered_at` vs local stamp vs updated/created
  // fallbacks) and mixed zones (UTC vs local).
  final List<Order> completedOrders = <Order>[
    _order(
      id: 1,
      orderId: '#NX9001',
      createdAt: DateTime(2024, 3, 12, 4, 20),
      updatedAt: DateTime(2024, 3, 12, 4, 20),
      deliveredAt: DateTime(2024, 3, 12, 18, 45),
    ),
    _order(
      id: 2,
      orderId: '#NX9002',
      createdAt: DateTime.utc(2024, 3, 11, 22, 5),
      updatedAt: DateTime.utc(2024, 3, 12, 1, 10),
      // Completion on a *different* day and time than creation.
      deliveredAt: DateTime.utc(2024, 3, 12, 9, 30, 15),
    ),
    _order(
      id: 3,
      orderId: '#NX9003',
      createdAt: DateTime(2026, 11, 30, 8, 15),
      updatedAt: DateTime(2026, 11, 30, 8, 15),
      // Completion instant expressed in UTC vs local must render identically.
      deliveredAt: DateTime.utc(2026, 11, 30, 10, 15),
    ),
    _order(
      id: 4,
      orderId: '#NX9004',
      createdAt: DateTime(2024, 1, 1, 0, 1),
      updatedAt: DateTime(2024, 3, 12, 23, 59),
      // No authoritative delivered_at: falls back to last update, in parity
      // with Order Details.
      deliveredAt: null,
    ),
  ];

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
    await OrderStore.instance.setOrders(completedOrders);
  });

  // ---------------------------------------------------------------- model

  test('shared timestamp selection matches Order Details rules', () {
    final OrderStore store = OrderStore.instance;

    for (final Order order in completedOrders) {
      final DateTime? fromStore = store.displayTimestampFor(order);
      final OrderStatus effective =
          store.statusFor(order.orderId) ?? order.status;
      expect(effective, OrderStatus.delivered);

      // Delivered: delivered_at -> local completion -> updated -> created.
      final DateTime? expected =
          order.deliveredAt ??
          store.deliveredAtOf(order.orderId) ??
          order.updatedAt ??
          order.createdAt;
      expect(fromStore, expected, reason: order.orderId);
    }

    // Pending orders keep createdAt and are untouched by status times.
    final Order pending = _order(
      id: 9,
      orderId: '#NX9099',
      createdAt: DateTime(2024, 3, 12, 4, 20),
      updatedAt: DateTime(2024, 3, 12, 18, 45),
      deliveredAt: DateTime(2024, 3, 12, 18, 45),
      status: OrderStatus.pending,
    );
    expect(store.displayTimestampFor(pending), DateTime(2024, 3, 12, 4, 20));
  });

  test('the helper returns the original instant untouched (no conversion)', () {
    for (final DateTime t in <DateTime>[
      DateTime(2024, 3, 12, 18, 45),
      DateTime.utc(2024, 3, 12, 18, 45),
      DateTime.parse('2024-03-12T18:45:00+05:30'),
      DateTime.parse('2024-03-12T13:15:00Z'),
    ]) {
      final Order order = _order(
        id: 1,
        orderId: '#X',
        createdAt: t,
        deliveredAt: t,
      );
      final DateTime? shown = OrderStore.instance.displayTimestampFor(order);
      expect(shown, isNotNull);
      expect(shown!.millisecondsSinceEpoch, t.millisecondsSinceEpoch);
      expect(
        shown.isUtc,
        t.isUtc,
        reason: 'zone flag preserved; conversion happens only in formatting',
      );
    }
  });

  test('same instant in any source zone renders identically once', () {
    final DateTime local = DateTime(2026, 11, 30, 10, 15).toLocal();
    final DateTime utc = DateTime.fromMillisecondsSinceEpoch(
      local.millisecondsSinceEpoch,
      isUtc: true,
    );

    final Order a = _order(
      id: 1,
      orderId: '#A',
      createdAt: local,
      deliveredAt: local,
    );
    final Order b = _order(
      id: 2,
      orderId: '#B',
      createdAt: utc,
      deliveredAt: utc,
    );

    final String renderedA = DemoOrders.formatDateTime(
      OrderStore.instance.displayTimestampFor(a)!,
    );
    final String renderedB = DemoOrders.formatDateTime(
      OrderStore.instance.displayTimestampFor(b)!,
    );
    expect(renderedA, renderedB);
    expect(renderedA, DemoOrders.formatDateTime(local));
  });

  test(
    'a locally recorded completion time is used when no server stamp exists',
    () async {
      final Order order = _order(
        id: 7,
        orderId: '#NXLOCAL',
        createdAt: DateTime(2024, 3, 12, 4, 20),
        updatedAt: DateTime(2024, 3, 12, 4, 20),
        deliveredAt: null,
        status: OrderStatus.confirmed,
      );
      await OrderStore.instance.setOrders(<Order>[order]);
      final DateTime completion = DateTime.utc(2026, 11, 30, 10, 15);
      await OrderStore.instance.markDelivered('#NXLOCAL', completion);

      final Order updated = OrderStore.instance.orderById('#NXLOCAL')!;
      final DateTime? shown = OrderStore.instance.displayTimestampFor(updated);
      expect(shown, completion);
      expect(
        DemoOrders.formatDateTime(shown!),
        DemoOrders.formatDateTime(completion),
      );
      // createdAt is untouched; statuses untouched.
      expect(updated.createdAt, DateTime(2024, 3, 12, 4, 20));
      expect(updated.status, OrderStatus.delivered);
    },
  );

  // ---------------------------------------------------------------- widget

  testWidgets(
    'Order List shows exactly the same completion date and time as Order Details',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: MyOrdersScreen()));
      await tester.pumpAndSettle();

      final OrderStore store = OrderStore.instance;

      for (final Order order in completedOrders) {
        final DateTime timestamp = store.displayTimestampFor(
          order,
          status: order.status,
        )!;
        final String expected = DemoOrders.formatDateTime(timestamp);
        // What the list must NOT show: the creation timestamp.
        final String createdLabel = DemoOrders.formatDateTime(order.createdAt!);

        // 1) Order List renders the shared completion timestamp.
        expect(
          find.text(expected),
          findsWidgets,
          reason: '${order.orderId}: list must show completion "$expected"',
        );
        if (createdLabel != expected) {
          expect(
            find.text(createdLabel),
            findsNothing,
            reason: '${order.orderId}: list must not show creation time',
          );
        }
      }

      // 2) Every order's list row matches its Order Details hero exactly.
      for (final Order order in completedOrders) {
        final DateTime timestamp = store.displayTimestampFor(
          order,
          status: order.status,
        )!;
        final String expected = DemoOrders.formatDateTime(timestamp);

        await tester.tap(find.text(order.orderId).first);
        await tester.pumpAndSettle();

        final Finder heroDate = find.byKey(const Key('order-hero-date'));
        expect(heroDate, findsOneWidget, reason: order.orderId);
        expect(
          tester
              .widget<Text>(
                find.descendant(of: heroDate, matching: find.byType(Text)),
              )
              .data,
          expected,
          reason: '${order.orderId}: details hero must match list "$expected"',
        );

        await tester.tap(find.byKey(PageHeader.backKey));
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets('non-completed orders still show creation time in both screens', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final DateTime created = DateTime(2024, 3, 12, 4, 20);
    await OrderStore.instance.setOrders(<Order>[
      _order(
        id: 5,
        orderId: '#NXPEND',
        createdAt: created,
        updatedAt: DateTime(2024, 3, 12, 18, 45),
        deliveredAt: null,
        status: OrderStatus.pending,
      ),
    ]);

    await tester.pumpWidget(const MaterialApp(home: MyOrdersScreen()));
    await tester.pumpAndSettle();

    final String label = DemoOrders.formatDateTime(created);
    expect(find.text(label), findsWidgets);

    await tester.tap(find.text('#NXPEND').first);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const Key('order-hero-date')),
              matching: find.byType(Text),
            ),
          )
          .data,
      label,
    );
    // The details pill uses the same Pending label as the list.
    expect(find.text('Pending'), findsWidgets);
  });
}

Order _order({
  required int id,
  required String orderId,
  required DateTime createdAt,
  DateTime? updatedAt,
  DateTime? deliveredAt,
  OrderStatus status = OrderStatus.delivered,
}) => Order(
  id: id,
  orderId: orderId,
  buyerId: 'buyer-$id',
  sellerId: 'seller-1',
  totalAmount: 100,
  deliveryCharges: 0,
  status: status,
  pickupType: PickupType.buyerPickup,
  createdAt: createdAt,
  updatedAt: updatedAt ?? createdAt,
  deliveredAt: deliveredAt,
  items: <OrderItem>[
    OrderItem(
      id: id * 10,
      orderId: id,
      productId: 1,
      quantity: 2,
      unit: 'kg',
      rate: 50,
      totalPrice: 100,
      productName: 'Fresh Tomatoes',
    ),
  ],
);
