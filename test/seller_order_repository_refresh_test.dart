import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/api_config.dart';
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

  test('a successful empty fetch clears the demo catalog', () async {
    await _configureSupabaseThroughAssetMock();
    AuthFlow.debugOverride = AuthFlow()..firebaseUid = 'seller-1';

    final _FakeOrderApi api = _FakeOrderApi(result: const <Order>[]);
    await SellerOrderRepository(api: api).refresh(OrderStore.instance);

    expect(OrderStore.instance.orders, isEmpty);
    expect(OrderStore.instance.loadError, isNull);
    expect(OrderStore.instance.isLoading, isFalse);
  });

  test('a failed fetch keeps cached/demo rows and reports an error', () async {
    await _configureSupabaseThroughAssetMock();
    AuthFlow.debugOverride = AuthFlow()..firebaseUid = 'seller-1';

    final _FakeOrderApi api = _FakeOrderApi(error: Exception('offline'));
    await SellerOrderRepository(api: api).refresh(OrderStore.instance);

    expect(OrderStore.instance.orders, isNotEmpty);
    expect(OrderStore.instance.loadError, 'Could not refresh orders.');
    expect(OrderStore.instance.isLoading, isFalse);
  });
}

class _FakeOrderApi extends SupabaseOrderApi {
  _FakeOrderApi({this.result = const <Order>[], this.error})
    : super(supabaseUrl: 'https://test.supabase.co', anonKey: 'test-anon-key');

  final List<Order> result;
  final Object? error;

  @override
  void setUserId(String? userId) {}

  @override
  Future<List<Order>> fetchOrders() async {
    if (error != null) throw error!;
    return result;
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
    return ByteData.sublistView(bytes);
  });
  await ApiConfig.load();
  messenger.setMockMessageHandler('flutter/assets', null);
}
