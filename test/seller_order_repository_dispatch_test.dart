import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:seller_app/data/delivery_order_sync_store.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/data/seller_order_repository.dart';
import 'package:seller_app/services/delivery_partner_api.dart';

Order _order({
  required String orderId,
  PickupType pickupType = PickupType.delivery,
  String? buyerPhone = '+919003122448',
  OrderStatus status = OrderStatus.accepted,
}) {
  return Order(
    id: 1,
    orderId: orderId,
    buyerId: 'buyer-1',
    sellerId: 'seller-1',
    totalAmount: 1450,
    deliveryCharges: 50,
    status: status,
    pickupType: pickupType,
    buyerName: 'Annapoorna Mess',
    buyerPhone: buyerPhone,
    buyerLocation: 'Trichy, Tamil Nadu',
    buyerLatitude: 10.7905,
    buyerLongitude: 78.7047,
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
  );
}

DeliveryPartnerApi _configuredApi(MockClient client) {
  return DeliveryPartnerApi(
    client: client,
    baseUrl: 'https://partner.test',
    ordersPath: '/v1/seller/orders',
    idTokenProvider: () async => 'firebase-id-token',
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('SellerOrderRepository.dispatchDeliveryOrder', () {
    test('sends when the seller accepts and marks the order accepted',
        () async {
      final String orderId = '#NXACCEPTOK';
      final Order order = _order(orderId: orderId, status: OrderStatus.pending);
      await OrderStore.instance.setOrders(<Order>[order]);

      final DeliveryPartnerApi api = _configuredApi(
        MockClient(
          (http.Request request) async => http.Response(
            jsonEncode(<String, dynamic>{
              'delivery_order_id': 'delivery-uuid-2',
              'order_code': 'VPN-2',
              'status': 'created',
              'notified_partners': 2,
            }),
            201,
            headers: <String, String>{'content-type': 'application/json'},
          ),
        ),
      );

      final DeliveryDispatchResult result = await SellerOrderRepository()
          .dispatchDeliveryOrder(order, api: api, enabled: true);

      expect(result.ok, isTrue);
      expect(result.deliveryOrderId, 'delivery-uuid-2');
      expect(
        OrderStore.instance.statusOf(
          orderId,
          fallback: OrderStatus.pending,
        ),
        OrderStatus.accepted,
      );
    });

    test('a failed send still accepts the order and reports the error',
        () async {
      final String orderId = '#NXACCEPTFAIL';
      final Order order = _order(orderId: orderId, status: OrderStatus.pending);
      await OrderStore.instance.setOrders(<Order>[order]);

      final DeliveryPartnerApi api = _configuredApi(
        MockClient(
          (http.Request request) async => http.Response(
            jsonEncode(<String, dynamic>{
              'error': <String, dynamic>{
                'code': 'INTERNAL',
                'message': 'Partner is unavailable',
              },
            }),
            503,
            headers: <String, String>{'content-type': 'application/json'},
          ),
        ),
      );

      final DeliveryDispatchResult result = await SellerOrderRepository()
          .dispatchDeliveryOrder(order, api: api, enabled: true);

      expect(result.ok, isFalse);
      expect(result.message, 'Partner is unavailable');
      expect(
        OrderStore.instance.statusOf(
          orderId,
          fallback: OrderStatus.pending,
        ),
        OrderStatus.accepted,
      );
    });
  });

  group('SellerOrderRepository.confirmDeliveryOrder', () {
    test('a failed request leaves the order in its previous status', () async {
      final String orderId = '#NXDISPATCHFAIL';
      final Order order = _order(orderId: orderId);
      await OrderStore.instance.setOrders(<Order>[order]);

      final DeliveryPartnerApi api = _configuredApi(
        MockClient(
          (http.Request request) async => http.Response(
            jsonEncode(<String, dynamic>{
              'error': <String, dynamic>{
                'code': 'INTERNAL',
                'message': 'Partner is unavailable',
              },
            }),
            503,
            headers: <String, String>{'content-type': 'application/json'},
          ),
        ),
      );

      final DeliveryDispatchResult result = await SellerOrderRepository()
          .confirmDeliveryOrder(order, api: api, enabled: true);

      expect(result.ok, isFalse);
      expect(result.retryable, isTrue);
      expect(result.deliveryOrderId, isNull);
      expect(
        OrderStore.instance.statusOf(
          orderId,
          fallback: OrderStatus.accepted,
        ),
        OrderStatus.accepted,
      );
      expect(
        await DeliveryOrderSyncStore.instance.linkFor(orderId),
        isNull,
      );
      expect(
        await DeliveryOrderSyncStore.instance.errorFor(orderId),
        'Partner is unavailable',
      );
    });

    test('a successful request stores the link and marks the order confirmed',
        () async {
      final String orderId = '#NXDISPATCHOK';
      final Order order = _order(orderId: orderId);
      await OrderStore.instance.setOrders(<Order>[order]);

      final DeliveryPartnerApi api = _configuredApi(
        MockClient(
          (http.Request request) async => http.Response(
            jsonEncode(<String, dynamic>{
              'delivery_order_id': 'delivery-uuid-1',
              'order_code': 'VPN-1',
              'status': 'created',
            }),
            201,
            headers: <String, String>{'content-type': 'application/json'},
          ),
        ),
      );

      final DeliveryDispatchResult result = await SellerOrderRepository()
          .confirmDeliveryOrder(order, api: api, enabled: true);

      expect(result.ok, isTrue);
      expect(result.deliveryOrderId, 'delivery-uuid-1');
      expect(
        OrderStore.instance.statusOf(
          orderId,
          fallback: OrderStatus.accepted,
        ),
        OrderStatus.confirmed,
      );
      final DeliveryOrderLink? link =
          await DeliveryOrderSyncStore.instance.linkFor(orderId);
      expect(link?.deliveryOrderId, 'delivery-uuid-1');
      expect(link?.orderCode, 'VPN-1');
    });

    test('a payload validation failure never calls the partner', () async {
      final String orderId = '#NXDISPATCHINVALID';
      final Order order = _order(orderId: orderId, buyerPhone: null);
      await OrderStore.instance.setOrders(<Order>[order]);
      bool called = false;

      final DeliveryPartnerApi api = _configuredApi(
        MockClient((http.Request request) async {
          called = true;
          return http.Response('{}', 201);
        }),
      );

      final DeliveryDispatchResult result = await SellerOrderRepository()
          .confirmDeliveryOrder(order, api: api, enabled: true);

      expect(called, isFalse);
      expect(result.ok, isFalse);
      expect(result.message, contains('phone number is missing'));
      expect(
        OrderStore.instance.statusOf(
          orderId,
          fallback: OrderStatus.accepted,
        ),
        OrderStatus.accepted,
      );
    });

    test('with the integration switched off the local flow is unchanged',
        () async {
      final String orderId = '#NXDISPATCHOFF';
      final Order order = _order(orderId: orderId);
      await OrderStore.instance.setOrders(<Order>[order]);
      bool called = false;

      final DeliveryPartnerApi api = _configuredApi(
        MockClient((http.Request request) async {
          called = true;
          return http.Response('{}', 201);
        }),
      );

      final DeliveryDispatchResult result = await SellerOrderRepository()
          .confirmDeliveryOrder(order, api: api);

      expect(called, isFalse);
      expect(result.ok, isTrue);
      expect(
        OrderStore.instance.statusOf(
          orderId,
          fallback: OrderStatus.accepted,
        ),
        OrderStatus.confirmed,
      );
    });

    test('buyer-pickup orders never call the partner', () async {
      final String orderId = '#NXDISPATCHPICKUP';
      final Order order = _order(
        orderId: orderId,
        pickupType: PickupType.buyerPickup,
      );
      await OrderStore.instance.setOrders(<Order>[order]);
      bool called = false;

      final DeliveryPartnerApi api = _configuredApi(
        MockClient((http.Request request) async {
          called = true;
          return http.Response('{}', 201);
        }),
      );

      final DeliveryDispatchResult result = await SellerOrderRepository()
          .confirmDeliveryOrder(order, api: api, enabled: true);

      expect(called, isFalse);
      expect(result.ok, isTrue);
      expect(
        OrderStore.instance.statusOf(
          orderId,
          fallback: OrderStatus.accepted,
        ),
        OrderStatus.confirmed,
      );
    });
  });

  group('SellerOrderRepository.handoverDeliveryOrder', () {
    test('sends the OTP to the linked partner order', () async {
      final String orderId = '#NXHANDOVEROK';
      final Order order = _order(orderId: orderId);
      await OrderStore.instance.setOrders(<Order>[order]);
      await DeliveryOrderSyncStore.instance.recordSuccess(
        orderId,
        deliveryOrderId: 'delivery-uuid-9',
        orderCode: 'VPN-9',
      );

      final List<http.Request> requests = <http.Request>[];
      final DeliveryPartnerApi api = _configuredApi(
        MockClient((http.Request request) async {
          requests.add(request);
          return http.Response(
            jsonEncode(<String, dynamic>{
              'status': 'picked_up',
              'handover_code': '1234',
            }),
            200,
            headers: <String, String>{'content-type': 'application/json'},
          );
        }),
      );

      final DeliveryDispatchResult result = await SellerOrderRepository()
          .handoverDeliveryOrder(order, '1234', api: api, enabled: true);

      expect(result.ok, isTrue);
      expect(result.deliveryOrderId, 'delivery-uuid-9');
      expect(requests, hasLength(1));
      expect(requests.single.method, 'POST');
      expect(
        requests.single.url.path,
        '/v1/seller/orders/delivery-uuid-9/handover',
      );
      final Map<String, dynamic> body =
          jsonDecode(requests.single.body) as Map<String, dynamic>;
      expect(body['code'], '1234');
      expect(body['seller_order_id'], orderId);
    });

    test('re-dispatches when no partner link exists yet', () async {
      final String orderId = '#NXHANDOVERNOLINK';
      final Order order = _order(orderId: orderId);
      await OrderStore.instance.setOrders(<Order>[order]);

      final List<String> paths = <String>[];
      final DeliveryPartnerApi api = _configuredApi(
        MockClient((http.Request request) async {
          paths.add(request.url.path);
          if (request.url.path.endsWith('/handover')) {
            return http.Response(
              jsonEncode(<String, dynamic>{'status': 'picked_up'}),
              200,
              headers: <String, String>{'content-type': 'application/json'},
            );
          }
          return http.Response(
            jsonEncode(<String, dynamic>{
              'delivery_order_id': 'delivery-uuid-10',
              'order_code': 'VPN-10',
              'status': 'created',
            }),
            201,
            headers: <String, String>{'content-type': 'application/json'},
          );
        }),
      );

      final DeliveryDispatchResult result = await SellerOrderRepository()
          .handoverDeliveryOrder(order, '1234', api: api, enabled: true);

      expect(result.ok, isTrue);
      expect(paths, hasLength(2));
      expect(paths.first, '/v1/seller/orders');
      expect(paths.last, '/v1/seller/orders/delivery-uuid-10/handover');
    });

    test('a rejected code reports the partner error', () async {
      final String orderId = '#NXHANDOVERBAD';
      final Order order = _order(orderId: orderId);
      await OrderStore.instance.setOrders(<Order>[order]);
      await DeliveryOrderSyncStore.instance.recordSuccess(
        orderId,
        deliveryOrderId: 'delivery-uuid-11',
      );

      final DeliveryPartnerApi api = _configuredApi(
        MockClient(
          (http.Request request) async => http.Response(
            jsonEncode(<String, dynamic>{
              'error': <String, dynamic>{
                'code': 'CODE_INVALID',
                'message': 'That handover code is not correct.',
              },
            }),
            400,
            headers: <String, String>{'content-type': 'application/json'},
          ),
        ),
      );

      final DeliveryDispatchResult result = await SellerOrderRepository()
          .handoverDeliveryOrder(order, '9999', api: api, enabled: true);

      expect(result.ok, isFalse);
      expect(result.message, 'That handover code is not correct.');
    });

    test('buyer-pickup orders skip the handover call', () async {
      final String orderId = '#NXHANDOVERPICKUP';
      final Order order = _order(
        orderId: orderId,
        pickupType: PickupType.buyerPickup,
      );
      await OrderStore.instance.setOrders(<Order>[order]);
      bool called = false;

      final DeliveryPartnerApi api = _configuredApi(
        MockClient((http.Request request) async {
          called = true;
          return http.Response('{}', 200);
        }),
      );

      final DeliveryDispatchResult result = await SellerOrderRepository()
          .handoverDeliveryOrder(order, '1234', api: api, enabled: true);

      expect(called, isFalse);
      expect(result.skipped, isTrue);
    });
  });
}
