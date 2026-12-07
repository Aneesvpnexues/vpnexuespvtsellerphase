import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/order_store.dart';

/// The customer app and seller app share one `orders.status` column with two
/// vocabularies. Every permitted value must land in exactly one seller state,
/// and case/whitespace variants must not silently become Pending.
void main() {
  test('seller statuses parse with case and whitespace tolerance', () {
    expect(OrderStatus.parseStatus('pending'), OrderStatus.pending);
    expect(OrderStatus.parseStatus(' Pending '), OrderStatus.pending);
    expect(OrderStatus.parseStatus('ACCEPTED'), OrderStatus.accepted);
    expect(OrderStatus.parseStatus(' Confirmed '), OrderStatus.confirmed);
    expect(OrderStatus.parseStatus('delivered'), OrderStatus.delivered);
    expect(OrderStatus.parseStatus('REJECTED'), OrderStatus.rejected);
    expect(OrderStatus.parseStatus('cancelled'), OrderStatus.cancelled);
  });

  test('customer-app aliases map to the right seller stage', () {
    // The customer app writes `placed` on creation: this is still a new order
    // waiting for the seller's decision.
    expect(OrderStatus.parseStatus('placed'), OrderStatus.pending);
    expect(OrderStatus.parseStatus(' PLACED '), OrderStatus.pending);

    // `preparing` means the seller is already working the order, so it must
    // not fall back to Pending and reappear as a new request.
    expect(OrderStatus.parseStatus('preparing'), OrderStatus.accepted);
    expect(OrderStatus.parseStatus('Preparing'), OrderStatus.accepted);
  });

  test('missing and future values degrade safely to Pending', () {
    expect(OrderStatus.parseStatus(null), OrderStatus.pending);
    expect(OrderStatus.parseStatus(''), OrderStatus.pending);
    expect(OrderStatus.parseStatus('   '), OrderStatus.pending);
    expect(OrderStatus.parseStatus('returned'), OrderStatus.pending);
  });

  test('display labels use Delivered for the delivered state', () {
    expect(OrderStatus.pending.label, 'Pending');
    expect(OrderStatus.accepted.label, 'Accepted');
    expect(OrderStatus.confirmed.label, 'Confirmed');
    expect(OrderStatus.delivered.label, 'Delivered');
    expect(OrderStatus.rejected.label, 'Rejected');
    expect(OrderStatus.cancelled.label, 'Cancelled');
  });
}
