import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/demo_orders.dart';
import 'package:seller_app/data/order_store.dart';

void main() {
  test('demo orders use today with distinct random-looking times', () {
    final DateTime today = DateTime.now();
    final List<Order> orders = DemoOrders.catalog;

    expect(orders, hasLength(9));

    final List<Order> todayOrders = orders.where((Order order) {
      final DateTime created = order.createdAt!;
      return created.year == today.year &&
          created.month == today.month &&
          created.day == today.day;
    }).toList();
    expect(todayOrders, hasLength(6));

    final Set<int> minuteOfDay = <int>{};
    for (final Order order in todayOrders) {
      expect(order.createdAt, isNotNull);
      expect(order.updatedAt, order.createdAt);
      // Distinct minute-of-day keeps demo list looking natural.
      expect(
        minuteOfDay.add(order.createdAt!.hour * 60 + order.createdAt!.minute),
        isTrue,
      );
    }
    expect(minuteOfDay.length, greaterThan(1));

    for (final Order order in orders) {
      expect(order.expectedPickupDate, isNotNull);
      expect(order.expectedPickupDate!.year, today.year);
      expect(order.expectedPickupDate!.month, today.month);
      expect(order.expectedPickupDate!.day, today.day);
    }

    final List<Order> deliveredOrders = orders
        .where((Order order) => order.status == OrderStatus.delivered)
        .toList();
    expect(deliveredOrders, isNotEmpty);
    for (final Order delivered in deliveredOrders) {
      expect(delivered.deliveredAt, delivered.createdAt);
    }

    final Order delivered = orders.singleWhere(
      (Order order) => order.orderId == '#NX4590',
    );
    expect(delivered.status, OrderStatus.delivered);
    expect(delivered.deliveredAt, delivered.createdAt);
  });
}
