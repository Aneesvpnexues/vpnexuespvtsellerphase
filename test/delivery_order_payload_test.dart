import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/delivery_order_payload.dart';
import 'package:seller_app/data/order_store.dart';

Order _deliveryOrder({
  String orderId = '#NX7001',
  String sellerId = 'seller-1',
  String? buyerName = 'Annapoorna Mess',
  String? buyerPhone = '+91 90031 22448',
  String? buyerLocation = 'Trichy, Tamil Nadu',
  PickupType pickupType = PickupType.delivery,
  List<OrderItem>? items,
  double? buyerLatitude = 10.7905,
  double? buyerLongitude = 78.7047,
}) {
  return Order(
    id: 1,
    orderId: orderId,
    buyerId: 'buyer-1',
    sellerId: sellerId,
    totalAmount: 1450,
    deliveryCharges: 50,
    status: OrderStatus.accepted,
    pickupType: pickupType,
    buyerName: buyerName,
    buyerPhone: buyerPhone,
    buyerLocation: buyerLocation,
    buyerNote: 'Deliver to the kitchen gate',
    buyerLatitude: buyerLatitude,
    buyerLongitude: buyerLongitude,
    expectedPickupDate: DateTime(2026, 12, 4),
    createdAt: DateTime.utc(2026, 12, 3, 10, 30),
    items:
        items ??
        const <OrderItem>[
          OrderItem(
            id: 123,
            orderId: 1,
            productId: 45,
            quantity: 25,
            unit: 'kg',
            rate: 24,
            totalPrice: 600,
            productName: 'Fresh Tomatoes',
          ),
          OrderItem(
            id: 124,
            orderId: 1,
            productId: 46,
            quantity: 20,
            unit: 'kg',
            rate: 40,
            totalPrice: 800,
            productName: 'Green Chillies',
          ),
        ],
  );
}

void main() {
  group('DeliveryOrderPayload', () {
    test('falls back to the signed-in seller for an unassigned order', () {
      final DeliveryOrderPayload payload = DeliveryOrderPayload.fromOrder(
        _deliveryOrder(sellerId: ''),
        sellerIdOverride: 'seller-local',
      );

      expect(payload.toJson()['seller_id'], 'seller-local');
    });

    test('maps a delivery order to the agreed request body', () {
      final DeliveryOrderPayload payload = DeliveryOrderPayload.fromOrder(
        _deliveryOrder(),
        sellerBusinessName: 'Green Farm Produce',
        sellerPhone: '98765 43210',
        sellerAddress: '12, Market Road, Salem',
        sellerLatitude: 11.6643,
        sellerLongitude: 78.146,
        confirmedAt: DateTime.utc(2026, 12, 3, 10, 31),
      );
      final Map<String, dynamic> json = payload.toJson();

      expect(json['source'], 'seller_app');
      expect(json['seller_order_id'], '#NX7001');
      expect(json['seller_id'], 'seller-1');

      final Map<String, dynamic> seller =
          json['seller'] as Map<String, dynamic>;
      expect(seller['business_name'], 'Green Farm Produce');
      expect(seller['phone'], '+919876543210');
      expect(seller['pickup_latitude'], 11.6643);

      final Map<String, dynamic> customer =
          json['customer'] as Map<String, dynamic>;
      expect(customer['name'], 'Annapoorna Mess');
      expect(customer['phone'], '+919003122448');

      final Map<String, dynamic> delivery =
          json['delivery'] as Map<String, dynamic>;
      expect(delivery['address'], 'Trichy, Tamil Nadu');
      expect(delivery['latitude'], 10.7905);
      expect(delivery['longitude'], 78.7047);
      expect(delivery['instructions'], 'Deliver to the kitchen gate');
      expect(delivery['scheduled_date'], '2026-12-04');
      expect(delivery['scheduled_slot'], isNull);

      final List<dynamic> items = json['items'] as List<dynamic>;
      expect(items, hasLength(2));
      final Map<String, dynamic> first = items.first as Map<String, dynamic>;
      expect(first['seller_item_id'], '123');
      expect(first['product_id'], '45');
      expect(first['quantity'], 25);
      expect(first['unit'], 'kg');
      expect(first['total_price'], 600.0);

      final Map<String, dynamic> amounts =
          json['amounts'] as Map<String, dynamic>;
      expect(amounts['subtotal'], 1400.0);
      expect(amounts['delivery_charges'], 50.0);
      expect(amounts['total'], 1450.0);
      expect(amounts['currency'], 'INR');

      final Map<String, dynamic> order = json['order'] as Map<String, dynamic>;
      expect(order['pickup_type'], 'delivery');
      expect(order['seller_status'], 'confirmed');
      expect(order['confirmed_at'], '2026-12-03T10:31:00.000Z');
      expect(order['placed_at'], '2026-12-03T10:30:00.000Z');

      expect(payload.hasDeliveryCoordinates, isTrue);
      expect(
        payload.warnings.any((String w) => w.contains('weight')),
        isTrue,
      );
    });

    test('omits coordinates and warns when the order has none', () {
      final DeliveryOrderPayload payload = DeliveryOrderPayload.fromOrder(
        _deliveryOrder(buyerLatitude: null, buyerLongitude: null),
      );
      final Map<String, dynamic> delivery =
          payload.toJson()['delivery'] as Map<String, dynamic>;

      expect(delivery.containsKey('latitude'), isFalse);
      expect(delivery.containsKey('longitude'), isFalse);
      expect(payload.hasDeliveryCoordinates, isFalse);
      expect(
        payload.warnings.any((String w) => w.contains('latitude/longitude')),
        isTrue,
      );
    });

    test('refuses a buyer-pickup order', () {
      expect(
        () => DeliveryOrderPayload.fromOrder(
          _deliveryOrder(pickupType: PickupType.buyerPickup),
        ),
        throwsA(
          isA<DeliveryOrderPayloadException>().having(
            (DeliveryOrderPayloadException e) => e.message,
            'message',
            contains('Only delivery orders'),
          ),
        ),
      );
    });

    test('reports every missing required field at once', () {
      try {
        DeliveryOrderPayload.fromOrder(
          _deliveryOrder(
            buyerName: '',
            buyerPhone: '',
            buyerLocation: '',
            items: const <OrderItem>[],
          ),
        );
        fail('expected DeliveryOrderPayloadException');
      } on DeliveryOrderPayloadException catch (error) {
        expect(error.issues.length, greaterThanOrEqualTo(4));
        expect(
          error.issues.any((String issue) => issue.contains('customer name')),
          isTrue,
        );
        expect(
          error.issues.any((String issue) => issue.contains('phone')),
          isTrue,
        );
        expect(
          error.issues.any((String issue) => issue.contains('address')),
          isTrue,
        );
        expect(
          error.issues.any((String issue) => issue.contains('product lines')),
          isTrue,
        );
      }
    });

    test('normalises an Indian mobile and rejects a malformed one', () {
      final DeliveryOrderPayload payload = DeliveryOrderPayload.fromOrder(
        _deliveryOrder(buyerPhone: '090031 22448'),
      );
      expect(
        (payload.toJson()['customer'] as Map<String, dynamic>)['phone'],
        '+919003122448',
      );

      expect(
        () => DeliveryOrderPayload.fromOrder(
          _deliveryOrder(buyerPhone: '12345'),
        ),
        throwsA(
          isA<DeliveryOrderPayloadException>().having(
            (DeliveryOrderPayloadException e) => e.message,
            'message',
            contains('not a valid Indian mobile number'),
          ),
        ),
      );
    });
  });
}
