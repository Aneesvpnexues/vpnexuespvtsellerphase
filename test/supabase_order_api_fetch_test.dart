import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:seller_app/data/api_error.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/data/supabase_order_api.dart';

void main() {
  test('order reads explicitly select the order-items foreign key', () async {
    final List<http.Request> requests = <http.Request>[];
    final SupabaseOrderApi api = SupabaseOrderApi(
      client: MockClient((http.Request request) async {
        requests.add(request);
        return http.Response('[]', 200);
      }),
      supabaseUrl: 'https://example.supabase.co',
      anonKey: 'anon-key',
    )..setUserId('seller-1');

    await api.fetchOrders();
    await api.fetchOrderById('#ORDER1');

    final List<http.Request> supabaseRequests = requests
        .where((http.Request r) => r.url.host.contains('supabase.co'))
        .toList();
    expect(supabaseRequests.length, greaterThanOrEqualTo(2));
    for (final http.Request request in supabaseRequests) {
      expect(
        request.url.queryParameters['select'],
        '*,order_items!order_items_order_id_fkey(*)',
      );
      expect(request.url.queryParameters['seller_id'], 'eq.seller-1');
    }

    api.close();
  });

  test(
    'order creation preserves UUID database IDs for item foreign keys',
    () async {
      late String databaseId;
      late Map<String, dynamic> orderBody;
      late Map<String, dynamic> itemBody;
      final SupabaseOrderApi api = SupabaseOrderApi(
        client: MockClient((http.Request request) async {
          if (request.method == 'POST' &&
              request.url.path.endsWith('/orders')) {
            orderBody = jsonDecode(request.body) as Map<String, dynamic>;
            databaseId = orderBody['id'] as String;
            return http.Response(
              jsonEncode(<Map<String, dynamic>>[
                <String, dynamic>{
                  'id': databaseId,
                  'order_id': orderBody['order_id'],
                },
              ]),
              201,
            );
          }
          if (request.method == 'POST' &&
              request.url.path.endsWith('/order_items')) {
            itemBody = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response('', 201);
          }
          return http.Response('[]', 200);
        }),
        supabaseUrl: 'https://example.supabase.co',
        anonKey: 'anon-key',
      )..setUserId('seller-1');

      await api.createOrder(
        buyerId: 'test-buyer',
        items: const <OrderItem>[
          OrderItem(
            id: 0,
            orderId: 0,
            productId: 12,
            quantity: 2,
            unit: 'kg',
            rate: 10,
            totalPrice: 20,
            productName: 'Onion',
            imageUrl: 'https://images.example.test/onion.jpg',
          ),
        ],
        subtotal: 20,
      );

      expect(orderBody['buyer_id'], 'test-buyer');
      expect(orderBody['user_id'], 'test-buyer');
      expect(itemBody['order_id'], databaseId);
      expect(itemBody['product_image'], 'https://images.example.test/onion.jpg');
      expect(itemBody['image_url'], 'https://images.example.test/onion.jpg');
      expect(
        databaseId,
        matches(
          RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
          ),
        ),
      );
      api.close();
    },
  );

  test(
    'order creation fails clearly when the response has no database ID',
    () async {
      int itemPostCount = 0;
      final SupabaseOrderApi api = SupabaseOrderApi(
        client: MockClient((http.Request request) async {
          if (request.method == 'POST' &&
              request.url.path.endsWith('/orders')) {
            return http.Response(
              jsonEncode(<Map<String, dynamic>>[
                <String, dynamic>{'order_id': '#NX12345'},
              ]),
              201,
            );
          }
          if (request.method == 'POST' &&
              request.url.path.endsWith('/order_items')) {
            itemPostCount++;
          }
          return http.Response('[]', 200);
        }),
        supabaseUrl: 'https://example.supabase.co',
        anonKey: 'anon-key',
      )..setUserId('seller-1');

      await expectLater(
        api.createOrder(
          buyerId: 'test-buyer',
          items: const <OrderItem>[
            OrderItem(
              id: 0,
              orderId: 0,
              productId: 12,
              quantity: 1,
              unit: 'kg',
              rate: 10,
              totalPrice: 10,
              productName: 'Onion',
            ),
          ],
          subtotal: 10,
        ),
        throwsA(isA<ApiException>()),
      );
      expect(itemPostCount, 0);
      api.close();
    },
  );
}
