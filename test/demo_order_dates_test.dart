import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/demo_orders.dart';
import 'package:seller_app/data/order_store.dart';

void main() {
  test('demo orders have consistent timestamps and distinct times', () {
    final List<Order> orders = DemoOrders.catalog;

    expect(orders, hasLength(9));

    final Set<int> minuteOfDay = <int>{};
    for (final Order order in orders) {
      expect(order.createdAt, isNotNull);
      expect(order.updatedAt, order.createdAt);
      expect(order.expectedPickupDate, isNotNull);
      // Distinct minute-of-day keeps demo list looking natural.
      minuteOfDay.add(order.createdAt!.hour * 60 + order.createdAt!.minute);
    }
    expect(minuteOfDay.length, greaterThan(1));

    final List<Order> deliveredOrders = orders
        .where((Order order) => order.status == OrderStatus.delivered)
        .toList();
    expect(deliveredOrders, isNotEmpty);
    for (final Order delivered in deliveredOrders) {
      expect(delivered.deliveredAt, delivered.createdAt);
    }
  });
}
