import 'order_store.dart';

/// The five order-list tabs. Kept outside the screen so the Home dashboard
/// shortcut and the My Orders list use exactly the same grouping.
enum OrderFilter {
  all('All'),
  pending('Pending'),
  active('Active'),
  completed('Completed'),
  closed('Closed');

  const OrderFilter(this.label);

  final String label;

  bool matches(OrderStatus status) => switch (this) {
    OrderFilter.all => true,
    OrderFilter.pending => status == OrderStatus.pending,
    OrderFilter.active =>
      status == OrderStatus.accepted || status == OrderStatus.confirmed,
    OrderFilter.completed => status == OrderStatus.delivered,
    OrderFilter.closed =>
      status == OrderStatus.rejected || status == OrderStatus.cancelled,
  };
}
