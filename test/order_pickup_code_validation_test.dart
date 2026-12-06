import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:seller_app/data/api_config.dart';

import 'fixtures/demo_orders.dart';

import 'package:seller_app/data/order_errors.dart';
import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/data/seller_order_repository.dart';
import 'package:seller_app/data/supabase_order_api.dart';
import 'package:seller_app/screens/order_pickup_code_screen.dart';
import 'package:seller_app/services/auth_flow.dart';

/// BUG-023: the pickup screen used to accept any four digits. These tests
/// cover the whole path — backend RPC, repository, store and widget — and
/// assert that a wrong code never moves the order to Confirmed.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AuthFlow.debugOverride = null;
    await OrderStore.instance.clear();
  });

  tearDown(() {
    AuthFlow.debugOverride = null;
  });

  // ------------------------------------------------------------- repository

  group('repository.confirmPickup', () {
    test('rejects non-numeric or short input before any lookup', () async {
      final Order order = _order(id: 20, orderId: '#FORMAT');
      await OrderStore.instance.setOrders(<Order>[order]);

      for (final String code in <String>['', '12', '12345', '12a4']) {
        await expectLater(
          SellerOrderRepository().confirmPickup(
            order.orderId,
            code,
            order: order,
          ),
          throwsA(isA<InvalidCompletionCodeException>()),
          reason: code,
        );
      }
      expect(
        OrderStore.instance.orderById(order.orderId)!.status,
        OrderStatus.accepted,
      );
    });

    test('a real order without a backend fails closed', () async {
      final Order real = _order(
        id: 21,
        orderId: '#REAL1',
        sellerId: 'seller-1',
        status: OrderStatus.accepted,
      );
      await OrderStore.instance.setOrders(<Order>[real]);

      await expectLater(
        SellerOrderRepository().confirmPickup(
          real.orderId,
          '1234',
          order: real,
        ),
        throwsA(
          isA<PickupVerificationException>().having(
            (PickupVerificationException e) => e.message,
            'message',
            'Internet needed to verify code.',
          ),
        ),
      );
      expect(
        OrderStore.instance.orderById(real.orderId)!.status,
        OrderStatus.accepted,
      );
    });

    test('local samples accept only their own order-bound test code', () async {
      final Order sample = DemoOrders.catalog.firstWhere(
        (Order order) => order.orderId == '#NX4582',
      );
      OrderStore.instance.enterSampleMode(DemoOrders.catalog);
      final _FakeOrderApi api = _FakeOrderApi(result: sample);
      final SellerOrderRepository repository = SellerOrderRepository(
        api: api,
      );

      expect(OrderStore.instance.samplePickupCodeFor(sample.orderId), '4582');
      await expectLater(
        repository.confirmPickup(sample.orderId, '0000', order: sample),
        throwsA(isA<InvalidCompletionCodeException>()),
      );
      expect(
        OrderStore.instance.orderById(sample.orderId)!.status,
        OrderStatus.accepted,
      );

      final Order verified = await repository.confirmPickup(
        sample.orderId,
        '4582',
        order: sample,
      );

      expect(verified.status, OrderStatus.confirmed);
      expect(api.confirmCalls, 0);
      expect(
        OrderStore.instance.orderById(sample.orderId)!.status,
        OrderStatus.confirmed,
      );
    });

    test('sample pickup codes are unavailable for real orders', () async {
      final Order real = _order(
        id: 20,
        orderId: '#NX4582',
        sellerId: 'seller-1',
        status: OrderStatus.accepted,
      );
      await OrderStore.instance.setOrders(<Order>[real]);

      expect(OrderStore.instance.samplePickupCodeFor(real.orderId), isNull);
    });

    test('sends a valid real code to the RPC and applies the row', () async {
      await _configureSupabaseThroughAssetMock();
      AuthFlow.debugOverride = AuthFlow()..firebaseUid = 'seller-1';
      final DateTime serverStamp = DateTime.utc(2026, 12, 2, 10, 30);
      final Order real = _order(
        id: 22,
        orderId: '#REAL2',
        sellerId: 'seller-1',
        status: OrderStatus.accepted,
      );
      await OrderStore.instance.setOrders(<Order>[real]);

      final _FakeOrderApi api = _FakeOrderApi(
        result: _order(
          id: 22,
          orderId: '#REAL2',
          sellerId: 'seller-1',
          status: OrderStatus.confirmed,
          statusChangedAt: serverStamp,
        ),
      );

      final Order confirmed = await SellerOrderRepository(api: api)
          .confirmPickup(real.orderId, ' 1234 ', order: real);

      expect(api.lastOrderId, '#REAL2');
      expect(api.lastCode, '1234');
      expect(confirmed.status, OrderStatus.confirmed);
      final Order stored = OrderStore.instance.orderById('#REAL2')!;
      expect(stored.status, OrderStatus.confirmed);
      expect(stored.statusChangedAt, serverStamp);
      // The RPC response carries no order_items; the loaded lines survive.
      expect(stored.itemCount, 1);
    });

    test('a server-side code rejection keeps the order accepted', () async {
      await _configureSupabaseThroughAssetMock();
      AuthFlow.debugOverride = AuthFlow()..firebaseUid = 'seller-1';
      final Order real = _order(
        id: 23,
        orderId: '#REAL3',
        sellerId: 'seller-1',
        status: OrderStatus.accepted,
      );
      await OrderStore.instance.setOrders(<Order>[real]);
      final _FakeOrderApi api = _FakeOrderApi(
        error: const InvalidCompletionCodeException(),
      );

      await expectLater(
        SellerOrderRepository(api: api)
            .confirmPickup(real.orderId, '9999', order: real),
        throwsA(isA<InvalidCompletionCodeException>()),
      );

      expect(
        OrderStore.instance.orderById('#REAL3')!.status,
        OrderStatus.accepted,
      );
    });

    test(
      'a network failure is reported, not treated as a wrong code',
      () async {
        await _configureSupabaseThroughAssetMock();
        AuthFlow.debugOverride = AuthFlow()..firebaseUid = 'seller-1';
        final Order real = _order(
          id: 24,
          orderId: '#REAL4',
          sellerId: 'seller-1',
          status: OrderStatus.accepted,
        );
        await OrderStore.instance.setOrders(<Order>[real]);
        final _FakeOrderApi api = _FakeOrderApi(error: Exception('offline'));

        await expectLater(
          SellerOrderRepository(api: api)
              .confirmPickup(real.orderId, '1234', order: real),
          throwsA(
            isA<PickupVerificationException>().having(
              (PickupVerificationException e) => e.message,
              'message',
              'Could not verify code. Try again.',
            ),
          ),
        );
        expect(
          OrderStore.instance.orderById('#REAL4')!.status,
          OrderStatus.accepted,
        );
      },
    );
  });

  // -------------------------------------------------------------------- API

  group('SupabaseOrderApi.confirmOrderPickup', () {
    test('POSTs the order id and code to the RPC and parses the row', () async {
      late http.Request captured;
      final SupabaseOrderApi api = SupabaseOrderApi(
        client: MockClient((http.Request request) async {
          captured = request;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'order': <String, dynamic>{
                'id': 'uuid-1',
                'order_id': '#NX4582',
                'status': 'confirmed',
                'status_changed_at': '2026-12-02T10:30:00Z',
              },
            }),
            200,
            headers: <String, String>{'content-type': 'application/json'},
          );
        }),
        supabaseUrl: 'https://test.supabase.co',
        anonKey: 'test-anon-key',
        idTokenProvider: () async => 'firebase-id-token',
      )..setUserId('seller-1');

      final Order updated = await api.confirmOrderPickup(
        orderId: '#NX4582',
        code: '4582',
      );

      expect(captured.method, 'POST');
      expect(captured.url.path, '/functions/v1/confirm-order-pickup');
      expect(captured.headers['authorization'], 'Bearer firebase-id-token');
      final Map<String, dynamic> body =
          jsonDecode(captured.body) as Map<String, dynamic>;
      expect(body['orderId'], '#NX4582');
      expect(body['code'], '4582');
      expect(updated.status, OrderStatus.confirmed);
      expect(updated.orderId, '#NX4582');
      expect(updated.statusChangedAt, DateTime.parse('2026-12-02T10:30:00Z'));
    });

    test('rejects a malformed Edge Function success payload', () async {
      final SupabaseOrderApi api = SupabaseOrderApi(
        client: MockClient((http.Request request) async {
          return http.Response(
            jsonEncode(<String, dynamic>{'unexpected': true}),
            200,
            headers: <String, String>{'content-type': 'application/json'},
          );
        }),
        supabaseUrl: 'https://test.supabase.co',
        anonKey: 'test-anon-key',
        idTokenProvider: () async => 'firebase-id-token',
      )..setUserId('seller-1');

      await expectLater(
        api.confirmOrderPickup(orderId: '#NX4582', code: '4582'),
        throwsA(isA<PickupVerificationException>()),
      );
    });

    test('maps invalid_completion_code to the wrong-code exception', () async {
      final SupabaseOrderApi api = SupabaseOrderApi(
        client: MockClient((http.Request request) async {
          return http.Response(
            jsonEncode(<String, dynamic>{'error': 'invalid_completion_code'}),
            400,
            headers: <String, String>{'content-type': 'application/json'},
          );
        }),
        supabaseUrl: 'https://test.supabase.co',
        anonKey: 'test-anon-key',
        idTokenProvider: () async => 'firebase-id-token',
      )..setUserId('seller-1');

      await expectLater(
        api.confirmOrderPickup(orderId: '#NX4582', code: '0000'),
        throwsA(isA<InvalidCompletionCodeException>()),
      );
    });

    test('a missing RPC is a verification failure, not a wrong code', () async {
      final SupabaseOrderApi api = SupabaseOrderApi(
        client: MockClient((http.Request request) async {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'code': 'PGRST202',
              'message': 'Could not find the function confirm_order_pickup',
            }),
            404,
            headers: <String, String>{'content-type': 'application/json'},
          );
        }),
        supabaseUrl: 'https://test.supabase.co',
        anonKey: 'test-anon-key',
        idTokenProvider: () async => 'firebase-id-token',
      )..setUserId('seller-1');

      await expectLater(
        api.confirmOrderPickup(orderId: '#NX4582', code: '4582'),
        throwsA(isA<PickupVerificationException>()),
      );
    });
  });

  group('SupabaseOrderApi.updateOrderStatus expectedStatus guard', () {
    test('adds the status filter to the PATCH', () async {
      late http.Request captured;
      final SupabaseOrderApi api = SupabaseOrderApi(
        client: MockClient((http.Request request) async {
          captured = request;
          return http.Response(
            jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{'order_id': '#NX4582', 'status': 'accepted'},
            ]),
            200,
            headers: <String, String>{'content-type': 'application/json'},
          );
        }),
        supabaseUrl: 'https://test.supabase.co',
        anonKey: 'test-anon-key',
      )..setUserId('seller-1');

      await api.updateOrderStatus(
        orderId: '#NX4582',
        status: OrderStatus.accepted,
        expectedStatus: OrderStatus.pending,
      );

      expect(captured.url.queryParameters['status'], 'eq.pending');
    });

    test('no matched row means the server already moved on', () async {
      final SupabaseOrderApi api = SupabaseOrderApi(
        client: MockClient((http.Request request) async {
          return http.Response(
            '[]',
            200,
            headers: <String, String>{'content-type': 'application/json'},
          );
        }),
        supabaseUrl: 'https://test.supabase.co',
        anonKey: 'test-anon-key',
      )..setUserId('seller-1');

      await expectLater(
        api.updateOrderStatus(
          orderId: '#NX4582',
          status: OrderStatus.accepted,
          expectedStatus: OrderStatus.pending,
        ),
        throwsA(isA<StaleOrderStatusException>()),
      );
    });
  });

  // ------------------------------------------------------------------ store

  test(
    'applyRemoteOrder keeps local items when the response has none',
    () async {
      final Order local = _order(
        id: 30,
        orderId: '#KEEP',
        status: OrderStatus.accepted,
      );
      await OrderStore.instance.setOrders(<Order>[local]);

      await OrderStore.instance.applyRemoteOrder(
        _order(
          id: 30,
          orderId: '#KEEP',
          status: OrderStatus.confirmed,
          items: const <OrderItem>[],
        ),
      );

      final Order stored = OrderStore.instance.orderById('#KEEP')!;
      expect(stored.status, OrderStatus.confirmed);
      expect(stored.itemCount, 1);
      expect(stored.items.single.productName, 'Fresh Tomatoes');
    },
  );

  // ---------------------------------------------------------------- widgets

  group('OrderPickupCodeScreen', () {
    testWidgets('a wrong code shows the error and does not navigate', (
      WidgetTester tester,
    ) async {
      _useTallViewport(tester);
      final Order order = _order(id: 40, orderId: '#UI-WRONG');
      await OrderStore.instance.setOrders(<Order>[order]);
      final _FakeRepository repository = _FakeRepository();

      await tester.pumpWidget(
        MaterialApp(
          home: OrderPickupCodeScreen(
            orderId: order.orderId,
            order: order,
            repository: repository,
          ),
        ),
      );

      await tester.enterText(
        find.byKey(const Key('pickup-code-field')),
        '0000',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('pickup-slide-bar')));
      await tester.pumpAndSettle();

      expect(repository.calls, 1);
      expect(find.text('Incorrect code. Try again.'), findsOneWidget);
      expect(find.text('Order completed'), findsNothing);
      expect(
        OrderStore.instance.orderById(order.orderId)!.status,
        OrderStatus.accepted,
      );

      // Editing the code clears the error immediately.
      await tester.enterText(find.byKey(const Key('pickup-code-field')), '45');
      await tester.pump();
      expect(find.text('Incorrect code. Try again.'), findsNothing);
    });

    testWidgets('a verified code returns the confirmed order to Active', (
      WidgetTester tester,
    ) async {
      _useTallViewport(tester);
      final Order order = _order(id: 41, orderId: '#UI-VALID');
      await OrderStore.instance.setOrders(<Order>[order]);
      final _FakeRepository repository = _FakeRepository();

      await tester.pumpWidget(
        MaterialApp(
          home: OrderPickupCodeScreen(
            orderId: order.orderId,
            order: order,
            repository: repository,
          ),
        ),
      );

      await tester.enterText(
        find.byKey(const Key('pickup-code-field')),
        '4582',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('pickup-slide-bar')));
      await tester.pumpAndSettle();

      expect(repository.calls, 1);
      expect(repository.lastCode, '4582');
      expect(find.text('My Orders'), findsOneWidget);
      expect(find.text('#UI-VALID'), findsOneWidget);
      expect(find.text('Order completed'), findsNothing);
    });

    testWidgets('a verification failure stays on the screen', (
      WidgetTester tester,
    ) async {
      _useTallViewport(tester);
      final Order order = _order(id: 42, orderId: '#UI-ERROR');
      await OrderStore.instance.setOrders(<Order>[order]);
      final _FakeRepository repository = _FakeRepository(
        onConfirm: (String orderId, String code) async {
          throw const PickupVerificationException(
            'Internet needed to verify code.',
          );
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: OrderPickupCodeScreen(
            orderId: order.orderId,
            order: order,
            repository: repository,
          ),
        ),
      );

      await tester.enterText(
        find.byKey(const Key('pickup-code-field')),
        '4582',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('pickup-slide-bar')));
      await tester.pumpAndSettle();

      expect(find.text('Internet needed to verify code.'), findsOneWidget);
      expect(find.text('Order completed'), findsNothing);
      expect(
        OrderStore.instance.orderById(order.orderId)!.status,
        OrderStatus.accepted,
      );
    });

    testWidgets('a second tap while verifying does not submit twice', (
      WidgetTester tester,
    ) async {
      _useTallViewport(tester);
      final Order order = _order(id: 43, orderId: '#UI-PENDING');
      await OrderStore.instance.setOrders(<Order>[order]);
      final Completer<Order> pending = Completer<Order>();
      final _FakeRepository repository = _FakeRepository(
        onConfirm: (String orderId, String code) => pending.future,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: OrderPickupCodeScreen(
            orderId: order.orderId,
            order: order,
            repository: repository,
          ),
        ),
      );

      await tester.enterText(
        find.byKey(const Key('pickup-code-field')),
        '4582',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('pickup-slide-bar')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('pickup-slide-bar')));
      await tester.pump();

      expect(repository.calls, 1);

      pending.complete(order.copyWith(status: OrderStatus.confirmed));
      await tester.pumpAndSettle();
      expect(find.text('My Orders'), findsOneWidget);
      expect(find.text('#UI-PENDING'), findsOneWidget);
    });
  });
}

void _useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Order _order({
  required int id,
  required String orderId,
  String sellerId = '',
  OrderStatus status = OrderStatus.accepted,
  DateTime? statusChangedAt,
  List<OrderItem>? items,
}) => Order(
  id: id,
  orderId: orderId,
  buyerId: 'buyer-$id',
  sellerId: sellerId,
  totalAmount: 100,
  deliveryCharges: 0,
  status: status,
  pickupType: PickupType.buyerPickup,
  statusChangedAt: statusChangedAt,
  buyerName: 'Buyer $id',
  items:
      items ??
      <OrderItem>[
        OrderItem(
          id: id * 10,
          orderId: id,
          productId: 1,
          quantity: 2,
          unit: 'kg',
          rate: 50,
          totalPrice: 100,
          productName: 'Fresh Tomatoes',
        ),
      ],
);

/// Stubs only the network write; every other behaviour stays real.
class _FakeOrderApi extends SupabaseOrderApi {
  _FakeOrderApi({this.result, this.error})
    : super(supabaseUrl: 'https://test.supabase.co', anonKey: 'test-anon-key');

  final Order? result;
  final Object? error;
  String? lastOrderId;
  String? lastCode;
  int confirmCalls = 0;

  @override
  void setUserId(String? userId) {}

  @override
  Future<Order> confirmOrderPickup({
    required Object orderId,
    required String code,
  }) async {
    confirmCalls++;
    lastOrderId = orderId.toString();
    lastCode = code;
    if (error != null) throw error!;
    return result!;
  }
}

/// Replaces the repository's network path for widget tests.
class _FakeRepository extends SellerOrderRepository {
  _FakeRepository({this.onConfirm});

  final Future<Order> Function(String orderId, String code)? onConfirm;
  int calls = 0;
  String? lastCode;

  @override
  Future<Order> confirmPickup(
    String orderId,
    String code, {
    Order? order,
  }) async {
    calls++;
    lastCode = code;
    if (onConfirm != null) return onConfirm!(orderId, code);
    if (code != '4582') {
      throw const InvalidCompletionCodeException();
    }
    final Order source = order ?? OrderStore.instance.orderById(orderId)!;
    return source.copyWith(status: OrderStatus.confirmed);
  }
}

/// Makes [ApiConfig.hasSupabaseCredentials] true for this test file. The
/// runtime config is normally loaded from the gitignored
/// `assets/config/supabase.json`, so the asset bundle is mocked for exactly
/// the duration of [ApiConfig.load].
Future<void> _configureSupabaseThroughAssetMock() async {
  final TestDefaultBinaryMessenger messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMessageHandler('flutter/assets', (ByteData? message) async {
    if (message == null) return null;
    final String key = utf8.decode(
      message.buffer.asUint8List(message.offsetInBytes, message.lengthInBytes),
    );
    if (key != 'assets/config/supabase.json') return null;
    final Uint8List bytes = Uint8List.fromList(
      utf8.encode(
        '{"SUPABASE_URL":"https://test.supabase.co",'
        '"SUPABASE_ANON_KEY":"test-anon-key"}',
      ),
    );
    return ByteData.view(bytes.buffer);
  });
  await ApiConfig.load();
  // Remove the mock so later widget tests can load images and fonts from the
  // normal test asset bundle again.
  messenger.setMockMessageHandler('flutter/assets', null);
}
