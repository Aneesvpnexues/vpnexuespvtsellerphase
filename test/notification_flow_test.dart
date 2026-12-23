import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/notification_store.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/screens/notifications_screen.dart';
import 'package:seller_app/screens/seller_home_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// BUG-001 / BUG-002 / BUG-003: notification count, navigation and the unread
/// badge all derive from the same pending-order data and persisted read flags.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
    await NotificationStore.instance.reset();

    Order order(String id, OrderStatus status) => Order(
      id: int.parse(id.replaceAll(RegExp(r'\D'), '')),
      orderId: id,
      buyerId: 'buyer-$id',
      sellerId: 'seller-1',
      totalAmount: 120,
      deliveryCharges: 20,
      status: status,
      pickupType: PickupType.delivery,
      createdAt: DateTime(2026, 12, 23, 10, 30),
      items: <OrderItem>[
        OrderItem(
          id: 1,
          orderId: 1,
          productId: 1,
          quantity: 1,
          unit: 'kg',
          rate: 100,
          totalPrice: 100,
          productName: 'Tomatoes',
        ),
      ],
    );

    // Two pending orders (one originally accepted, moved by the seller),
    // plus orders that must never be presented as new.
    await OrderStore.instance.setOrders(<Order>[
      order('#NX4580', OrderStatus.pending),
      order('#NX4582', OrderStatus.accepted),
      order('#NX4581', OrderStatus.accepted),
      order('#NX4579', OrderStatus.confirmed),
      order('#NX4578', OrderStatus.delivered),
    ]);
    await OrderStore.instance.markOrder('#NX4582', OrderStatus.pending);
    OrderStore.instance.setFeed(<OrderSummary>[
      const OrderSummary(orderId: '#NX4582', status: OrderStatus.pending),
      const OrderSummary(orderId: '#NX4580', status: OrderStatus.pending),
      const OrderSummary(orderId: '#NX4581', status: OrderStatus.accepted),
      const OrderSummary(orderId: '#NX4579', status: OrderStatus.confirmed),
      const OrderSummary(orderId: '#NX4578', status: OrderStatus.delivered),
    ]);
    // Only the store-verified notice has already been read.
    await NotificationStore.instance.markRead(
      NotificationStore.storeVerifiedId,
    );
  });

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: SellerHomeScreen()));
    // Home has looping animations, so settle on fixed frames and let the
    // one-shot arrival timers fire instead of waiting for all animations.
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
  }

  test('new order ids and count exclude accepted and delivered orders', () {
    expect(OrderStore.instance.newOrdersCount, 2);
    expect(OrderStore.instance.newOrderIds.toSet(), <String>{
      '#NX4580',
      '#NX4582',
    });
    expect(OrderStore.instance.activeOrdersCount, 1);

    final AppNotification newOrders = NotificationStore.instance.notifications
        .firstWhere(
          (AppNotification item) => item.kind == NotificationKind.newOrders,
        );
    expect(newOrders.orderCount, 2);
    expect(newOrders.read, isFalse);
    expect(NotificationStore.instance.unreadCount, 1);
  });

  testWidgets(
    'new orders notification opens only those orders and clears badge',
    (WidgetTester tester) async {
      await pumpHome(tester);

      expect(
        find.descendant(
          of: find.byKey(const Key('home-notifications')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('home-notifications')));
      await tester.pump();
      // The header button shakes for 420 ms before it pushes the route.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(NotificationsScreen), findsOneWidget);
      expect(find.text('2 new orders'), findsOneWidget);

      await tester.tap(find.text('2 new orders'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('My Orders'), findsOneWidget);
      expect(find.text('#NX4580'), findsOneWidget);
      expect(find.text('#NX4582'), findsOneWidget);
      expect(find.text('#NX4581'), findsNothing);
      expect(find.text('#NX4579'), findsNothing);
      expect(find.text('#NX4578'), findsNothing);

      // Viewing the list marked everything read; Home rebuild shows a clear
      // badge, and the read flags were written to the local store.
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .popUntil((Route<dynamic> route) => route.isFirst);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 3));
      expect(
        find.descendant(
          of: find.byKey(const Key('home-notifications')),
          matching: find.text('1'),
        ),
        findsNothing,
      );
      expect(
        NotificationStore.instance.notifications.every(
          (AppNotification item) => item.read,
        ),
        isTrue,
      );
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('seller_notification_reads_v1'), isNotNull);
    },
  );

  testWidgets('opening the notification list marks everything read', (
    WidgetTester tester,
  ) async {
    await pumpHome(tester);
    expect(NotificationStore.instance.unreadCount, 1);

    await tester.tap(find.byKey(const Key('home-notifications')));
    await tester.pump();
    // The header button shakes for 420 ms before it pushes the route.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(NotificationStore.instance.unreadCount, 0);
    expect(find.text('2 new orders'), findsOneWidget);
  });

  test(
    'a newly pending order becomes unread after the old set was read',
    () async {
      await NotificationStore.instance.markAllRead();
      expect(NotificationStore.instance.unreadCount, 0);

      OrderStore.instance.setFeed(<OrderSummary>[
        const OrderSummary(orderId: '#NX4582', status: OrderStatus.pending),
        const OrderSummary(orderId: '#NX4580', status: OrderStatus.pending),
        const OrderSummary(orderId: '#NX4577', status: OrderStatus.pending),
      ]);

      final AppNotification newOrders = NotificationStore.instance.notifications
          .firstWhere(
            (AppNotification item) => item.kind == NotificationKind.newOrders,
          );
      expect(newOrders.orderCount, 3);
      expect(newOrders.read, isFalse);
      expect(NotificationStore.instance.unreadCount, 1);
    },
  );
}
