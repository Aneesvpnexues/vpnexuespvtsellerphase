import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/notification_store.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// BUG-001: dashboard and notification counts must come from the same order
/// statuses, with local status moves applied and no duplicate counting.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Order makeOrder(
    String orderId,
    OrderStatus status, {
    String? buyerName,
    String? buyerLocation,
    String? buyerPhone,
  }) {
    return Order(
      id: orderId.hashCode,
      orderId: orderId,
      buyerId: 'buyer-$orderId',
      sellerId: 'seller-1',
      totalAmount: 100,
      deliveryCharges: 0,
      status: status,
      pickupType: PickupType.buyerPickup,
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

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
    await NotificationStore.instance.reset();
  });

  test(
    'active and new counts follow the statuses of the real orders',
    () async {
      await OrderStore.instance.setOrders(<Order>[
        makeOrder('#ON1001', OrderStatus.accepted),
        makeOrder('#ON1002', OrderStatus.pending),
        makeOrder('#ON1003', OrderStatus.confirmed),
        makeOrder('#ON1004', OrderStatus.delivered),
      ]);

      expect(OrderStore.instance.activeOrdersCount, 1);
      expect(OrderStore.instance.newOrdersCount, 1);
      expect(OrderStore.instance.newOrderIds, <String>['#ON1002']);

      // Accepting the pending order moves it out of "new" into "active".
      await OrderStore.instance.markOrder('#ON1002', OrderStatus.accepted);

      expect(OrderStore.instance.activeOrdersCount, 2);
      expect(OrderStore.instance.newOrdersCount, 0);
      expect(OrderStore.instance.newOrderIds, isEmpty);
    },
  );

  test('published order-list feed drives the same counts', () async {
    OrderStore.instance.setFeed(<OrderSummary>[
      const OrderSummary(orderId: '#ON2010', status: OrderStatus.pending),
      const OrderSummary(orderId: '#ON2011', status: OrderStatus.pending),
      const OrderSummary(orderId: '#ON2012', status: OrderStatus.accepted),
    ]);

    expect(OrderStore.instance.newOrdersCount, 2);
    expect(OrderStore.instance.activeOrdersCount, 1);

    await OrderStore.instance.markOrder('#ON2010', OrderStatus.delivered);

    expect(OrderStore.instance.newOrdersCount, 1);
    expect(OrderStore.instance.newOrderIds, <String>['#ON2011']);
    expect(OrderStore.instance.activeOrdersCount, 1);
  });

  test('the same order is never counted twice across both sources', () async {
    await OrderStore.instance.setOrders(<Order>[
      makeOrder('#ON3000', OrderStatus.pending),
    ]);
    OrderStore.instance.setFeed(const <OrderSummary>[
      OrderSummary(orderId: '#ON3000', status: OrderStatus.pending),
    ]);

    expect(OrderStore.instance.newOrdersCount, 1);
    expect(OrderStore.instance.newOrderIds, <String>['#ON3000']);
  });

  test(
    'notifications and dashboard counts ignore orders hidden by My Orders',
    () async {
      final Order empty = makeOrder('#ON-EMPTY', OrderStatus.pending).copyWith(
        items: const <OrderItem>[],
      );
      await OrderStore.instance.setOrders(<Order>[
        makeOrder('#ON-A', OrderStatus.pending),
        makeOrder('#ON-B', OrderStatus.pending),
        empty,
        makeOrder('#ON-C', OrderStatus.delivered),
      ]);
      // Even if a stale feed still publishes the empty order, it must not
      // inflate the "3 new orders" notification over the 2 visible pending rows.
      OrderStore.instance.setFeed(<OrderSummary>[
        const OrderSummary(orderId: '#ON-A', status: OrderStatus.pending),
        const OrderSummary(orderId: '#ON-B', status: OrderStatus.pending),
        const OrderSummary(orderId: '#ON-EMPTY', status: OrderStatus.pending),
        const OrderSummary(orderId: '#ON-C', status: OrderStatus.delivered),
      ]);

      expect(OrderStore.instance.newOrdersCount, 2);
      expect(OrderStore.instance.newOrderIds.toSet(), <String>{'#ON-A', '#ON-B'});
      expect(OrderStore.instance.dashboardCounts.total, 3);
      expect(OrderStore.instance.dashboardCounts.progress, 2);
      expect(OrderStore.instance.dashboardCounts.complete, 1);
      final AppNotification notice = NotificationStore.instance.notifications
          .firstWhere((AppNotification n) => n.kind == NotificationKind.newOrders);
      expect(notice.orderCount, 2);

      // Once the empty order's items arrive, it becomes visible everywhere.
      OrderStore.instance.upsertOrderDetails(
        makeOrder('#ON-EMPTY', OrderStatus.pending),
      );
      expect(OrderStore.instance.newOrdersCount, 3);
      expect(OrderStore.instance.dashboardCounts.progress, 3);
      expect(
        NotificationStore.instance.notifications
            .firstWhere((AppNotification n) => n.kind == NotificationKind.newOrders)
            .orderCount,
        3,
      );
    },
  );

  test('orderForId returns the exact order and its buyer fields', () async {
    await OrderStore.instance.setOrders(<Order>[
      makeOrder(
        '#ON4001',
        OrderStatus.pending,
        buyerName: 'Annapoorna Mess',
        buyerLocation: 'Trichy, Tamil Nadu',
        buyerPhone: '+91 90031 22448',
      ),
      makeOrder('#ON4002', OrderStatus.accepted, buyerName: 'Akash Stores'),
    ]);

    final Order selected = OrderStore.instance.orderForId('#ON4001')!;
    expect(selected.buyerName, 'Annapoorna Mess');
    expect(selected.buyerLocation, 'Trichy, Tamil Nadu');
    expect(selected.buyerPhone, '+91 90031 22448');
    expect(OrderStore.instance.orderForId('#ON4040'), isNull);
  });

  test('Order.fromJson keeps buyer contact fields when present', () {
    final Order parsed = Order.fromJson(<String, dynamic>{
      'order_id': '#ON5000',
      'buyer_name': 'Hotel Green Leaf',
      'buyer_location': 'Erode, Tamil Nadu',
      'buyer_phone': '+91 98450 12345',
      'status': 'pending',
    });

    expect(parsed.buyerName, 'Hotel Green Leaf');
    expect(parsed.buyerLocation, 'Erode, Tamil Nadu');
    expect(parsed.buyerPhone, '+91 98450 12345');
  });

  test('Order.fromJson reads a buyer-shaped row and its items', () {
    final Order parsed = Order.fromJson(<String, dynamic>{
      'id': 'af0db56d-4ff1-408a-b459-ce8957b43b62',
      'order_id': '#ON6000',
      'seller_id': '',
      'status': 'placed',
      'delivery_fee': 40,
      'delivery_enabled': true,
      'pickup_type': 'buyer_pickup',
      'customer_name': 'Hotel Green Leaf',
      'customer_phone': '+91 98450 12345',
      'delivery_address': '12, Market Road, Erode',
      'order_items': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': '543e3cb0-9a8d-465b-8625-3b60a793ecb9',
          'product_id': 'p-1',
          'name': 'Fresh Tomatoes',
          'image_url': 'https://example.com/tomato.jpg',
          'current_price': 24,
          'quantity': 3,
        },
      ],
    });

    expect(parsed.id, 0);
    expect(parsed.orderId, '#ON6000');
    expect(parsed.status, OrderStatus.pending);
    expect(parsed.pickupType, PickupType.delivery);
    expect(parsed.deliveryEnabled, isTrue);
    expect(parsed.deliveryCharges, 40);
    expect(parsed.buyerName, 'Hotel Green Leaf');
    expect(parsed.buyerPhone, '+91 98450 12345');
    expect(parsed.buyerLocation, '12, Market Road, Erode');
    expect(parsed.items.single.productName, 'Fresh Tomatoes');
    expect(parsed.items.single.imageUrl, 'https://example.com/tomato.jpg');
    expect(parsed.items.single.rate, 24);
    expect(parsed.items.single.totalPrice, 72);
  });
}
