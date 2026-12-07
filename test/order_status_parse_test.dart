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

  test('display labels use Completed for the delivered state', () {
    expect(OrderStatus.pending.displayLabel, 'Pending');
    expect(OrderStatus.accepted.displayLabel, 'Accepted');
    expect(OrderStatus.confirmed.displayLabel, 'Confirmed');
    expect(OrderStatus.delivered.displayLabel, 'Completed');
    expect(OrderStatus.rejected.displayLabel, 'Rejected');
    expect(OrderStatus.cancelled.displayLabel, 'Cancelled');
  });

  test('seller lifecycle permits only valid forward or closing transitions', () {
    expect(
      OrderStatus.pending.canTransitionTo(OrderStatus.accepted),
      isTrue,
    );
    expect(
      OrderStatus.pending.canTransitionTo(OrderStatus.rejected),
      isTrue,
    );
    expect(
      OrderStatus.pending.canTransitionTo(OrderStatus.delivered),
      isFalse,
    );
    expect(
      OrderStatus.accepted.canTransitionTo(OrderStatus.confirmed),
      isTrue,
    );
    expect(
      OrderStatus.confirmed.canTransitionTo(OrderStatus.delivered),
      isTrue,
    );
    expect(
      OrderStatus.confirmed.canTransitionTo(OrderStatus.rejected),
      isFalse,
    );

    for (final OrderStatus terminal in <OrderStatus>[
      OrderStatus.delivered,
      OrderStatus.rejected,
      OrderStatus.cancelled,
    ]) {
      expect(terminal.isTerminal, isTrue, reason: terminal.value);
      expect(
        terminal.canTransitionTo(OrderStatus.accepted),
        isFalse,
        reason: terminal.value,
      );
    }
  });
}
