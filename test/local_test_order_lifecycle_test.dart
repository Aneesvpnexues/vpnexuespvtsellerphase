import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/order_errors.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/data/seller_order_repository.dart';
import 'package:seller_app/data/session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App-created `#NXT…` test orders (My Orders → "Test order") live only in
/// the local [OrderStore]; they are never inserted into Supabase. Their
/// whole lifecycle must therefore stay local. Regressing this sent the
/// pickup code to the debug backend RPC, which cannot find the row and
/// surfaced "Order already completed." for the correct code.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String orderId = '#NXT471060';

  Order localTestOrder() => Order(
    id: 471060,
    orderId: orderId,
    buyerId: 'test-buyer-1',
    sellerId: 'seller-app-test',
    totalAmount: 349,
    deliveryCharges: 29,
    status: OrderStatus.pending,
    pickupType: PickupType.delivery,
    buyerName: 'Test Customer',
    buyerLocation: 'Anna Nagar, Chennai',
    buyerPhone: '+919876543210',
    buyerLatitude: 13.0850,
    buyerLongitude: 80.2101,
    createdAt: DateTime(2026, 12, 14, 17, 28),
    items: const <OrderItem>[
      OrderItem(
        id: 1,
        orderId: 471060,
        productId: 1,
        quantity: 2,
        unit: 'kg',
        rate: 160,
        totalPrice: 320,
        productName: 'Sample Tomatoes',
      ),
    ],
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
    await OrderStore.instance.setOrders(<Order>[localTestOrder()]);
  });

  test('isLocalTestOrderId matches only app-created #NXT orders', () {
    expect(isLocalTestOrderId(orderId), isTrue);
    expect(isLocalTestOrderId('#AN-TEST-20261203124025-F1'), isFalse);
    expect(isLocalTestOrderId('#NX4582'), isFalse);
    expect(isLocalTestOrderId('#ON7001'), isFalse);
  });

  test(
    'accept -> pickup(1234) -> delivered works locally with no backend row',
    () async {
      final SellerOrderRepository repository = SellerOrderRepository();

      await repository.updateStatus(
        orderId,
        OrderStatus.accepted,
        order: OrderStore.instance.orderById(orderId),
      );
      expect(
        OrderStore.instance.statusOf(
          orderId,
          fallback: OrderStatus.pending,
        ),
        OrderStatus.accepted,
      );

      // Wrong code: rejected locally, order stays Accepted.
      await expectLater(
        repository.confirmPickup(orderId, '0000'),
        throwsA(isA<InvalidCompletionCodeException>()),
      );
      expect(
        OrderStore.instance.statusOf(
          orderId,
          fallback: OrderStatus.pending,
        ),
        OrderStatus.accepted,
      );

      // Correct test code: confirmed locally (previously this hit the
      // backend RPC and failed with "Order already completed.").
      final Order confirmed = await repository.confirmPickup(
        orderId,
        SessionStore.testOrderPickupCode,
      );
      expect(confirmed.status, OrderStatus.confirmed);
      expect(
        OrderStore.instance.statusOf(
          orderId,
          fallback: OrderStatus.pending,
        ),
        OrderStatus.confirmed,
      );

      await repository.markDelivered(
        orderId,
        order: OrderStore.instance.orderById(orderId),
      );
      expect(
        OrderStore.instance.statusOf(
          orderId,
          fallback: OrderStatus.pending,
        ),
        OrderStatus.delivered,
      );
      expect(OrderStore.instance.deliveredAtOf(orderId), isNotNull);
    },
  );
}
