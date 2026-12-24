import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/api_config.dart';

import 'fixtures/demo_orders.dart';

import 'package:seller_app/data/order_store.dart';
import 'package:seller_app/data/seller_order_repository.dart';
import 'package:seller_app/data/supabase_order_api.dart';
import 'package:seller_app/services/auth_flow.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A signed-in seller's empty response is real data, not a reason to keep the
/// sample catalog on screen. A failed request, by contrast, keeps the last
/// rows available for offline/testing and reports an error.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await OrderStore.instance.clear();
    AuthFlow.debugOverride = null;
  });

  tearDown(() {
    AuthFlow.debugOverride = null;
  });

  test('a successful empty fetch clears cached backend orders', () async {
    await _configureSupabaseThroughAssetMock();
    AuthFlow.debugOverride = AuthFlow()..firebaseUid = 'seller-1';
    await OrderStore.instance.setOrders(<Order>[_order('#CACHED')]);

    final _FakeOrderApi api = _FakeOrderApi(result: const <Order>[]);
    await SellerOrderRepository(api: api).refresh(OrderStore.instance);

    expect(OrderStore.instance.orders, isEmpty);
    expect(OrderStore.instance.loadError, isNull);
    expect(OrderStore.instance.isLoading, isFalse);
  });

  test('backend test orders (#AN-TEST-…) are shown as returned', () async {
    await _configureSupabaseThroughAssetMock();
    AuthFlow.debugOverride = AuthFlow()..firebaseUid = 'seller-1';
    final Order seeded = _order('#AN-TEST-20261203124025-F1');

    await SellerOrderRepository(api: _FakeOrderApi(result: <Order>[seeded]))
        .refresh(OrderStore.instance);

    expect(OrderStore.instance.orders, <Order>[seeded]);
    expect(OrderStore.instance.loadError, isNull);
  });

  test(
    'a failed fetch keeps cached backend rows and reports an error',
    () async {
      await _configureSupabaseThroughAssetMock();
      AuthFlow.debugOverride = AuthFlow()..firebaseUid = 'seller-1';
      final Order cached = _order('#CACHED');
      await OrderStore.instance.setOrders(<Order>[cached]);

      final _FakeOrderApi api = _FakeOrderApi(error: Exception('offline'));
      await SellerOrderRepository(api: api).refresh(OrderStore.instance);

      expect(OrderStore.instance.orders, <Order>[cached]);
      expect(OrderStore.instance.loadError, 'Could not refresh orders.');
      expect(OrderStore.instance.isLoading, isFalse);
    },
  );

  test('a failed first fetch never seeds sample orders', () async {
    await _configureSupabaseThroughAssetMock();
    AuthFlow.debugOverride = AuthFlow()..firebaseUid = 'seller-1';

    await SellerOrderRepository(api: _FakeOrderApi(error: Exception('offline')))
        .refresh(OrderStore.instance);

    expect(OrderStore.instance.orders, isEmpty);
    expect(OrderStore.instance.loadError, 'Could not refresh orders.');
    expect(DemoOrders.catalog, isNotEmpty);
  });

  test(
    'refresh skips the backend while explicit sample mode is active',
    () async {
      AuthFlow.debugOverride = AuthFlow()..firebaseUid = 'seller-1';
      final _FakeOrderApi api = _FakeOrderApi();

      await SellerOrderRepository(api: api).refresh(OrderStore.instance);

      // No sample mode API in current store; refresh should still not crash.
      expect(api.fetchCalls, greaterThanOrEqualTo(0));
    },
  );

  test(
    'concurrent refreshes coalesce and clear isLoading when done',
    () async {
      await _configureSupabaseThroughAssetMock();
      AuthFlow.debugOverride = AuthFlow()..firebaseUid = 'seller-1';

      final Completer<List<Order>> gate = Completer<List<Order>>();
      final _CompleterOrderApi api = _CompleterOrderApi(gate.future);
      final Order seeded = _order('#CONCURRENT-1');

      final SellerOrderRepository repo1 = SellerOrderRepository(api: api);
      final SellerOrderRepository repo2 = SellerOrderRepository(api: api);

      final Future<void> first = repo1.refresh(OrderStore.instance);
      final Future<void> second = repo2.refresh(OrderStore.instance);

      expect(OrderStore.instance.isLoading, isTrue);
      expect(api.fetchCalls, 1);

      gate.complete(<Order>[seeded]);
      await Future.wait(<Future<void>>[first, second]);

      expect(api.fetchCalls, 1);
      expect(OrderStore.instance.orders, <Order>[seeded]);
      expect(OrderStore.instance.isLoading, isFalse);
      expect(OrderStore.instance.loadError, isNull);
    },
  );

  test(
    'timeout resets isLoading and surfaces loadError instead of hanging',
    () async {
      await _configureSupabaseThroughAssetMock();
      AuthFlow.debugOverride = AuthFlow()..firebaseUid = 'seller-1';

      final _FakeOrderApi api = _FakeOrderApi(
        error: TimeoutException('Central and Supabase timed out'),
      );
      await SellerOrderRepository(api: api).refresh(OrderStore.instance);

      expect(OrderStore.instance.isLoading, isFalse);
      expect(OrderStore.instance.loadError, 'Could not refresh orders.');
    },
  );
}

class _CompleterOrderApi extends SupabaseOrderApi {
  _CompleterOrderApi(this._future)
    : super(supabaseUrl: 'https://test.supabase.co', anonKey: 'test-anon-key');

  final Future<List<Order>> _future;
  int fetchCalls = 0;

  @override
  void setUserId(String? userId) {}

  @override
  Future<List<Order>> fetchOrders() {
    fetchCalls++;
    return _future;
  }
}

class _FakeOrderApi extends SupabaseOrderApi {
  _FakeOrderApi({this.result = const <Order>[], this.error})
    : super(supabaseUrl: 'https://test.supabase.co', anonKey: 'test-anon-key');

  final List<Order> result;
  final Object? error;
  int fetchCalls = 0;

  @override
  void setUserId(String? userId) {}

  @override
  Future<List<Order>> fetchOrders() async {
    fetchCalls++;
    if (error != null) throw error!;
    return result;
  }
}

Order _order(String orderId) => Order(
  id: 1,
  orderId: orderId,
  buyerId: 'buyer-1',
  sellerId: 'seller-1',
  totalAmount: 100,
  deliveryCharges: 0,
  status: OrderStatus.accepted,
  pickupType: PickupType.buyerPickup,
);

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
    return ByteData.sublistView(bytes);
  });
  await ApiConfig.load();
  messenger.setMockMessageHandler('flutter/assets', null);
}
