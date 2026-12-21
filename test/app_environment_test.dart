import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:seller_app/data/api_error.dart';
import 'package:seller_app/data/order_errors.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/data/session_store.dart';
import 'package:seller_app/data/supabase_order_api.dart';
import 'package:seller_app/data/supabase_product_api.dart';
import 'package:seller_app/services/app_environment.dart';
import 'package:seller_app/services/auth_flow.dart';

void main() {
  setUp(() {
    AppEnvironment.debugForceTestAuthBypass = false;
    AppEnvironment.debugForceTestOrderReads = false;
    AppEnvironment.debugForceTestDataWrites = false;
    SessionStore.instance.endSession();
  });

  tearDown(() {
    AppEnvironment.debugForceTestAuthBypass = false;
    AppEnvironment.debugForceTestOrderReads = false;
    AppEnvironment.debugForceTestDataWrites = false;
    SessionStore.instance.endSession();
  });

  test('the test-auth override requires an explicit debug opt-in', () {
    AppEnvironment.debugForceTestAuthBypass = false;
    expect(AppEnvironment.testAuthBypassEnabled, isFalse);

    AppEnvironment.debugForceTestAuthBypass = true;

    expect(AppEnvironment.testAuthBypassEnabled, isTrue);
  });

  test('a normal debug build defaults to the real Firebase OTP flow', () {
    AppEnvironment.debugForceTestAuthBypass = null;
    AppEnvironment.debugForceTestOrderReads = null;
    AppEnvironment.debugForceTestDataWrites = null;

    expect(AppEnvironment.testAuthBypassEnabled, isFalse);
    expect(AppEnvironment.testOrderReadsEnabled, isFalse);
    expect(AppEnvironment.testDataWritesEnabled, isFalse);
  });

  test('debug OTP verification creates no Firebase identity', () async {
    AppEnvironment.debugForceTestAuthBypass = true;
    final AuthFlow flow = AuthFlow()..e164Phone = '+94771234567';

    expect(
      await flow.verifyOtp('000000'),
      'Incorrect OTP. Check the code and try again.',
    );
    expect(flow.verified, isFalse);
    expect(flow.firebaseUid, isNull);

    expect(await flow.verifyOtp(SessionStore.validOtp), isNull);
    expect(flow.verified, isTrue);
    expect(flow.firebaseUid, isNull);
    expect(flow.getIdToken(), completion(isNull));
  });

  test('a debug test-auth build cannot call the real-order API', () async {
    AppEnvironment.debugForceTestAuthBypass = true;
    var requests = 0;
    final SupabaseOrderApi api = SupabaseOrderApi(
      client: MockClient((request) async {
        requests++;
        throw StateError('A debug test session must not make this request.');
      }),
      supabaseUrl: 'https://test.supabase.co',
      anonKey: 'test-anon-key',
    )..setUserId('local-test-seller');

    await expectLater(
      api.fetchOrders(),
      throwsA(
        isA<ApiException>().having(
          (ApiException error) => error.message,
          'message',
          'Development test sessions cannot access real orders.',
        ),
      ),
    );
    expect(requests, 0);
  });

  test(
    'an explicitly enabled local test session can read only its owner',
    () async {
      AppEnvironment.debugForceTestAuthBypass = true;
      AppEnvironment.debugForceTestOrderReads = true;
      SessionStore.instance.startSession(
        phone: SessionStore.testDataSellerPhoneE164,
        userName: 'Test Seller',
        method: SessionStore.loginMethod,
        localUserId: 'legacy-profile-id',
        testOrderSellerId: 'stored-firebase-owner-id',
      );

      final List<http.Request> requests = <http.Request>[];
      final SupabaseOrderApi api = SupabaseOrderApi(
        client: MockClient((http.Request request) async {
          requests.add(request);
          return http.Response('[]', 200);
        }),
        supabaseUrl: 'https://test.supabase.co',
        anonKey: 'test-anon-key',
      )..setUserId('stored-firebase-owner-id');

      await expectLater(api.fetchOrders(), completion(isEmpty));
      expect(requests, hasLength(1));
      expect(
        requests.single.url.queryParameters['seller_id'],
        'eq.stored-firebase-owner-id',
      );
      api.close();
    },
  );

  test('a local test session cannot read a different seller owner', () async {
    AppEnvironment.debugForceTestAuthBypass = true;
    AppEnvironment.debugForceTestOrderReads = true;
    SessionStore.instance.startSession(
      phone: SessionStore.testDataSellerPhoneE164,
      userName: 'Test Seller',
      method: SessionStore.loginMethod,
      localUserId: 'legacy-profile-id',
      testOrderSellerId: 'stored-firebase-owner-id',
    );

    var requests = 0;
    final SupabaseOrderApi api = SupabaseOrderApi(
      client: MockClient((http.Request request) async {
        requests++;
        return http.Response('[]', 200);
      }),
      supabaseUrl: 'https://test.supabase.co',
      anonKey: 'test-anon-key',
    )..setUserId('another-seller');

    await expectLater(api.fetchOrders(), throwsA(isA<ApiException>()));
    expect(requests, 0);
    api.close();
  });

  test('a local test session cannot read a different seller owner', () async {
    AppEnvironment.debugForceTestAuthBypass = true;
    AppEnvironment.debugForceTestOrderReads = true;
    SessionStore.instance.startSession(
      phone: '+919876543219',
      userName: 'Other Local Seller',
      method: SessionStore.loginMethod,
      localUserId: 'other-local-profile-id',
      testOrderSellerId: 'other-owner-id',
    );

    var requests = 0;
    final SupabaseOrderApi api = SupabaseOrderApi(
      client: MockClient((http.Request request) async {
        requests++;
        return http.Response('[]', 200);
      }),
      supabaseUrl: 'https://test.supabase.co',
      anonKey: 'test-anon-key',
    )..setUserId('stored-firebase-owner-id');

    await expectLater(api.fetchOrders(), throwsA(isA<ApiException>()));
    expect(requests, 0);
    api.close();
  });

  test('the debug order-read opt-in never permits an order write', () async {
    AppEnvironment.debugForceTestAuthBypass = true;
    AppEnvironment.debugForceTestOrderReads = true;
    SessionStore.instance.startSession(
      phone: SessionStore.testDataSellerPhoneE164,
      userName: 'Test Seller',
      method: SessionStore.loginMethod,
      localUserId: 'legacy-profile-id',
      testOrderSellerId: 'stored-firebase-owner-id',
    );

    var requests = 0;
    final SupabaseOrderApi api = SupabaseOrderApi(
      client: MockClient((http.Request request) async {
        requests++;
        return http.Response('[]', 200);
      }),
      supabaseUrl: 'https://test.supabase.co',
      anonKey: 'test-anon-key',
    )..setUserId('stored-firebase-owner-id');

    await expectLater(
      api.updateOrderStatus(orderId: '#TEST1', status: OrderStatus.accepted),
      throwsA(
        isA<ApiException>().having(
          (ApiException error) => error.message,
          'message',
          'Development test sessions are read-only. Enable test data writes to modify orders.',
        ),
      ),
    );
    expect(requests, 0);
    api.close();
  });

  test(
    'the explicit test-data write opt-in can update only the matched order',
    () async {
      AppEnvironment.debugForceTestAuthBypass = true;
      AppEnvironment.debugForceTestOrderReads = true;
      AppEnvironment.debugForceTestDataWrites = true;
      SessionStore.instance.startSession(
        phone: SessionStore.testDataSellerPhoneE164,
        userName: 'Test Seller',
        method: SessionStore.loginMethod,
        localUserId: 'legacy-profile-id',
        testOrderSellerId: 'stored-firebase-owner-id',
      );

      final List<http.Request> requests = <http.Request>[];
      final SupabaseOrderApi api = SupabaseOrderApi(
        client: MockClient((http.Request request) async {
          requests.add(request);
          return http.Response(
            '[{"id": 1, "order_id": "#TEST1", '
            '"seller_id": "stored-firebase-owner-id", '
            '"status": "accepted"}]',
            200,
          );
        }),
        supabaseUrl: 'https://test.supabase.co',
        anonKey: 'test-anon-key',
      )..setUserId('stored-firebase-owner-id');

      final Order updated = await api.updateOrderStatus(
        orderId: '#TEST1',
        status: OrderStatus.accepted,
        expectedStatus: OrderStatus.pending,
      );

      expect(updated.status, OrderStatus.accepted);
      expect(requests, hasLength(1));
      expect(requests.single.method, 'PATCH');
      expect(
        requests.single.url.queryParameters['seller_id'],
        'eq.stored-firebase-owner-id',
      );
      api.close();
    },
  );

  test('test pickup confirmation uses the guarded test-only RPC', () async {
    AppEnvironment.debugForceTestAuthBypass = true;
    AppEnvironment.debugForceTestOrderReads = true;
    AppEnvironment.debugForceTestDataWrites = true;
    SessionStore.instance.startSession(
      phone: SessionStore.testDataSellerPhoneE164,
      userName: 'Test Seller',
      method: SessionStore.loginMethod,
      localUserId: 'legacy-profile-id',
      testOrderSellerId: 'stored-firebase-owner-id',
    );

    late http.Request request;
    final SupabaseOrderApi api = SupabaseOrderApi(
      client: MockClient((http.Request captured) async {
        request = captured;
        return http.Response(
          '{"ok":true,"order":{"id":1,"order_id":"#NX-TEST1",'
          '"seller_id":"stored-firebase-owner-id","status":"confirmed"}}',
          200,
        );
      }),
      supabaseUrl: 'https://test.supabase.co',
      anonKey: 'test-anon-key',
    )..setUserId('stored-firebase-owner-id');

    final Order updated = await api.confirmOrderPickup(
      orderId: '#NX-TEST1',
      code: SessionStore.testOrderPickupCode,
    );

    expect(request.method, 'POST');
    expect(request.url.path, '/rest/v1/rpc/confirm_debug_test_order_pickup');
    expect(request.body, contains('"p_seller_id":"stored-firebase-owner-id"'));
    expect(updated.status, OrderStatus.confirmed);
    api.close();
  });

  test(
    'test pickup confirmation maps a wrong code from the test-only RPC',
    () async {
      AppEnvironment.debugForceTestAuthBypass = true;
      AppEnvironment.debugForceTestOrderReads = true;
      AppEnvironment.debugForceTestDataWrites = true;
      SessionStore.instance.startSession(
        phone: SessionStore.testDataSellerPhoneE164,
        userName: 'Test Seller',
        method: SessionStore.loginMethod,
        localUserId: 'legacy-profile-id',
        testOrderSellerId: 'stored-firebase-owner-id',
      );

      var requests = 0;
      final SupabaseOrderApi api = SupabaseOrderApi(
        client: MockClient((http.Request request) async {
          requests++;
          return http.Response(
            '{"ok":false,"error":"invalid_completion_code"}',
            200,
          );
        }),
        supabaseUrl: 'https://test.supabase.co',
        anonKey: 'test-anon-key',
      )..setUserId('stored-firebase-owner-id');

      await expectLater(
        api.confirmOrderPickup(orderId: '#NX-TEST1', code: '0000'),
        throwsA(isA<InvalidCompletionCodeException>()),
      );
      expect(requests, 1);
      api.close();
    },
  );

  test('a missing test pickup RPC gives its setup requirement', () async {
    AppEnvironment.debugForceTestAuthBypass = true;
    AppEnvironment.debugForceTestOrderReads = true;
    AppEnvironment.debugForceTestDataWrites = true;
    SessionStore.instance.startSession(
      phone: SessionStore.testDataSellerPhoneE164,
      userName: 'Test Seller',
      method: SessionStore.loginMethod,
      localUserId: 'legacy-profile-id',
      testOrderSellerId: 'stored-firebase-owner-id',
    );

    final SupabaseOrderApi api = SupabaseOrderApi(
      client: MockClient(
        (http.Request request) async => http.Response('', 404),
      ),
      supabaseUrl: 'https://test.supabase.co',
      anonKey: 'test-anon-key',
    )..setUserId('stored-firebase-owner-id');

    await expectLater(
      api.confirmOrderPickup(
        orderId: '#NX-TEST1',
        code: SessionStore.testOrderPickupCode,
      ),
      throwsA(
        isA<PickupVerificationException>().having(
          (PickupVerificationException error) => error.message,
          'message',
          contains('032_debug_test_order_pickup.sql'),
        ),
      ),
    );
    api.close();
  });

  test(
    'a missing RPC still completes demo pickup on the test database',
    () async {
      AppEnvironment.debugForceTestAuthBypass = true;
      AppEnvironment.debugForceTestOrderReads = true;
      AppEnvironment.debugForceTestDataWrites = true;
      SessionStore.instance.startSession(
        phone: SessionStore.testDataSellerPhoneE164,
        userName: 'Test Seller',
        method: SessionStore.loginMethod,
        localUserId: 'legacy-profile-id',
        testOrderSellerId: 'stored-firebase-owner-id',
      );

      final List<http.Request> requests = <http.Request>[];
      final SupabaseOrderApi api = SupabaseOrderApi(
        client: MockClient((http.Request request) async {
          requests.add(request);
          if (request.url.path.contains('/rpc/')) {
            return http.Response('', 404);
          }
          return http.Response(
            '[{"id": 1, "order_id": "#NX-TEST1", '
            '"seller_id": "stored-firebase-owner-id", "status": "confirmed"}]',
            200,
          );
        }),
        supabaseUrl: 'https://josthmsndbjviwnszgml.supabase.co',
        anonKey: 'test-anon-key',
      )..setUserId('stored-firebase-owner-id');

      final Order updated = await api.confirmOrderPickup(
        orderId: '#NX-TEST1',
        code: SessionStore.testOrderPickupCode,
      );

      expect(updated.status, OrderStatus.confirmed);
      expect(requests, hasLength(2));
      final http.Request patch = requests.last;
      expect(patch.method, 'PATCH');
      expect(patch.url.path, '/rest/v1/orders');
      expect(patch.url.queryParameters['order_id'], 'eq.#NX-TEST1');
      expect(
        patch.url.queryParameters['seller_id'],
        'eq.stored-firebase-owner-id',
      );
      expect(patch.url.queryParameters['status'], 'eq.accepted');
      expect(patch.body, contains('"status":"confirmed"'));
      api.close();
    },
  );

  test(
    'a demo fallback still rejects any code other than the demo code',
    () async {
      AppEnvironment.debugForceTestAuthBypass = true;
      AppEnvironment.debugForceTestOrderReads = true;
      AppEnvironment.debugForceTestDataWrites = true;
      SessionStore.instance.startSession(
        phone: SessionStore.testDataSellerPhoneE164,
        userName: 'Test Seller',
        method: SessionStore.loginMethod,
        localUserId: 'legacy-profile-id',
        testOrderSellerId: 'stored-firebase-owner-id',
      );

      var writes = 0;
      final SupabaseOrderApi api = SupabaseOrderApi(
        client: MockClient((http.Request request) async {
          if (request.method == 'PATCH') writes++;
          return http.Response('', 404);
        }),
        supabaseUrl: 'https://josthmsndbjviwnszgml.supabase.co',
        anonKey: 'test-anon-key',
      )..setUserId('stored-firebase-owner-id');

      await expectLater(
        api.confirmOrderPickup(orderId: '#NX-TEST1', code: '0000'),
        throwsA(isA<InvalidCompletionCodeException>()),
      );
      expect(writes, 0);
      api.close();
    },
  );

  test(
    'the explicit test-data write opt-in scopes product reads and writes',
    () async {
      AppEnvironment.debugForceTestAuthBypass = true;
      AppEnvironment.debugForceTestOrderReads = true;
      AppEnvironment.debugForceTestDataWrites = true;
      SessionStore.instance.startSession(
        phone: SessionStore.testDataSellerPhoneE164,
        userName: 'Test Seller',
        method: SessionStore.loginMethod,
        localUserId: 'legacy-profile-id',
        testOrderSellerId: 'stored-firebase-owner-id',
      );

      final List<http.Request> requests = <http.Request>[];
      final SupabaseProductApi api = SupabaseProductApi(
        client: MockClient((http.Request request) async {
          requests.add(request);
          return http.Response(request.method == 'GET' ? '[]' : '', 204);
        }),
        supabaseUrl: 'https://test.supabase.co',
        anonKey: 'test-anon-key',
      );

      await expectLater(api.fetchProducts(), completion(isEmpty));
      await api.deleteProduct('product-1');

      expect(requests, hasLength(2));
      for (final http.Request request in requests) {
        expect(
          request.url.queryParameters['user_id'],
          'eq.stored-firebase-owner-id',
        );
      }
      expect(requests.last.method, 'DELETE');
      api.close();
    },
  );
}
