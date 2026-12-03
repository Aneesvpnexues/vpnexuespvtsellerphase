import 'package:flutter_test/flutter_test.dart';

import 'fixtures/demo_orders.dart';

import 'package:seller_app/data/order_store.dart';

void main() {
  test('demo orders use today with distinct random-looking times', () {
    final DateTime today = DateTime.now();
    final List<Order> orders = DemoOrders.catalog;

    expect(orders, hasLength(5));

    final Set<int> minuteOfDay = <int>{};
    for (final Order order in orders) {
      expect(order.createdAt, isNotNull);
      expect(order.createdAt!.year, today.year);
      expect(order.createdAt!.month, today.month);
      expect(order.createdAt!.day, today.day);
      expect(order.updatedAt, order.createdAt);
      expect(order.expectedPickupDate, isNotNull);
      expect(order.expectedPickupDate!.year, today.year);
      expect(order.expectedPickupDate!.month, today.month);
      expect(order.expectedPickupDate!.day, today.day);
      expect(
        minuteOfDay.add(order.createdAt!.hour * 60 + order.createdAt!.minute),
        isTrue,
      );
    }

    final Order delivered = orders.singleWhere(
      (Order order) => order.status == OrderStatus.delivered,
    );
    expect(delivered.deliveredAt, delivered.createdAt);
  });
}
