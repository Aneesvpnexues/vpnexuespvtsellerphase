import 'package:flutter_test/flutter_test.dart';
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

      expect(OrderStore.instance.acceptedOrdersCount, 1);
      expect(OrderStore.instance.newOrdersCount, 1);
      expect(OrderStore.instance.newOrderIds, <String>['#ON1002']);
      expect(OrderStore.instance.dashboardCounts.active, 2);

      // Accepting the pending order moves it out of "new" into "active".
      await OrderStore.instance.markOrder('#ON1002', OrderStatus.accepted);

      expect(OrderStore.instance.acceptedOrdersCount, 2);
      expect(OrderStore.instance.newOrdersCount, 0);
      expect(OrderStore.instance.newOrderIds, isEmpty);
      expect(OrderStore.instance.dashboardCounts.active, 3);
    },
  );

  test('published order-list feed drives the same counts', () async {
    OrderStore.instance.setFeed(<OrderSummary>[
      const OrderSummary(orderId: '#ON2010', status: OrderStatus.pending),
      const OrderSummary(orderId: '#ON2011', status: OrderStatus.pending),
      const OrderSummary(orderId: '#ON2012', status: OrderStatus.accepted),
    ]);

    expect(OrderStore.instance.newOrdersCount, 2);
    expect(OrderStore.instance.acceptedOrdersCount, 1);

    await OrderStore.instance.markOrder('#ON2010', OrderStatus.delivered);

    expect(OrderStore.instance.newOrdersCount, 1);
    expect(OrderStore.instance.newOrderIds, <String>['#ON2011']);
    expect(OrderStore.instance.acceptedOrdersCount, 1);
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
}
