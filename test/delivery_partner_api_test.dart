import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:seller_app/data/delivery_order_payload.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/services/delivery_partner_api.dart';

DeliveryOrderPayload _payload() {
  return DeliveryOrderPayload.fromOrder(
    Order(
      id: 1,
      orderId: '#NX7001',
      buyerId: 'buyer-1',
      sellerId: 'seller-1',
      totalAmount: 1450,
      deliveryCharges: 50,
      status: OrderStatus.accepted,
      pickupType: PickupType.delivery,
      buyerName: 'Annapoorna Mess',
      buyerPhone: '+919003122448',
      buyerLocation: 'Trichy, Tamil Nadu',
      buyerLatitude: 10.7905,
      buyerLongitude: 78.7047,
      createdAt: DateTime.utc(2026, 12, 3, 10, 30),
      items: const <OrderItem>[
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
      ],
    ),
  );
}

DeliveryPartnerApi _api(
  MockClient client, {
  Future<String?> Function()? idTokenProvider,
}) {
  return DeliveryPartnerApi(
    client: client,
    baseUrl: 'https://partner.test',
    ordersPath: '/v1/seller/orders',
    idTokenProvider: idTokenProvider ?? () async => 'firebase-id-token',
  );
}

void main() {
  group('DeliveryPartnerApi', () {
    test('posts the payload with auth and an idempotency key', () async {
      late http.Request captured;
      final MockClient client = MockClient((http.Request request) async {
        captured = request;
        return http.Response(
          jsonEncode(<String, dynamic>{
            'delivery_order_id': '3f1c2b7e-9d4a-4c1e-8f2a-1b2c3d4e5f60',
            'order_code': 'VPN-2048',
            'status': 'created',
          }),
          201,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });

      final DeliveryOrderSyncResult result = await _api(
        client,
      ).syncConfirmedOrder(_payload(), idempotencyKey: 'seller-1:#NX7001');

      expect(result.deliveryOrderId, '3f1c2b7e-9d4a-4c1e-8f2a-1b2c3d4e5f60');
      expect(result.orderCode, 'VPN-2048');
      expect(result.status, 'created');

      expect(
        captured.url.toString(),
        'https://partner.test/v1/seller/orders',
      );
      expect(captured.method, 'POST');
      expect(captured.headers['authorization'], 'Bearer firebase-id-token');
      expect(captured.headers['idempotency-key'], 'seller-1:#NX7001');
      expect(captured.headers.containsKey('apikey'), isFalse);

      final Map<String, dynamic> body =
          jsonDecode(captured.body) as Map<String, dynamic>;
      expect(body['seller_order_id'], '#NX7001');
      expect(body['seller_id'], 'seller-1');
    });

    test('surfaces a partner validation error without marking it retryable',
        () async {
      final MockClient client = MockClient(
        (http.Request request) async => http.Response(
          jsonEncode(<String, dynamic>{
            'error': <String, dynamic>{
              'code': 'MISSING_DROP_COORDINATES',
              'message': 'Drop coordinates are required',
            },
          }),
          422,
          headers: <String, String>{'content-type': 'application/json'},
        ),
      );

      expect(
        () => _api(
          client,
        ).syncConfirmedOrder(_payload(), idempotencyKey: 'seller-1:#NX7001'),
        throwsA(
          isA<DeliveryPartnerException>()
              .having(
                (DeliveryPartnerException e) => e.code,
                'code',
                'MISSING_DROP_COORDINATES',
              )
              .having(
                (DeliveryPartnerException e) => e.retryable,
                'retryable',
                isFalse,
              )
              .having(
                (DeliveryPartnerException e) => e.statusCode,
                'statusCode',
                422,
              ),
        ),
      );
    });

    test('marks a timeout as retryable', () async {
      final MockClient client = MockClient(
        (http.Request request) async => throw TimeoutException('slow'),
      );

      expect(
        () => _api(
          client,
        ).syncConfirmedOrder(_payload(), idempotencyKey: 'seller-1:#NX7001'),
        throwsA(
          isA<DeliveryPartnerException>()
              .having(
                (DeliveryPartnerException e) => e.code,
                'code',
                'TIMEOUT',
              )
              .having(
                (DeliveryPartnerException e) => e.retryable,
                'retryable',
                isTrue,
              ),
        ),
      );
    });

    test('refuses to send without an auth token', () async {
      final MockClient client = MockClient(
        (http.Request request) async => http.Response('{}', 201),
      );
      final DeliveryPartnerApi api = _api(
        client,
        idTokenProvider: () async => null,
      );

      expect(
        () => api.syncConfirmedOrder(
          _payload(),
          idempotencyKey: 'seller-1:#NX7001',
        ),
        throwsA(
          isA<DeliveryPartnerException>().having(
            (DeliveryPartnerException e) => e.code,
            'code',
            'UNAUTHENTICATED',
          ),
        ),
      );
    });

    test('refuses to send when the base URL is not configured', () async {
      final DeliveryPartnerApi api = DeliveryPartnerApi(
        client: MockClient((http.Request request) async => http.Response('{}', 201)),
        baseUrl: '',
        ordersPath: '/v1/seller/orders',
        idTokenProvider: () async => 'token',
      );

      expect(
        () => api.syncConfirmedOrder(
          _payload(),
          idempotencyKey: 'seller-1:#NX7001',
        ),
        throwsA(
          isA<DeliveryPartnerException>().having(
            (DeliveryPartnerException e) => e.code,
            'code',
            'NOT_CONFIGURED',
          ),
        ),
      );
    });
  });
}
