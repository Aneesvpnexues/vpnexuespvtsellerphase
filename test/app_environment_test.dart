import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:seller_app/data/api_error.dart';
import 'package:seller_app/data/session_store.dart';
import 'package:seller_app/data/supabase_order_api.dart';
import 'package:seller_app/services/app_environment.dart';
import 'package:seller_app/services/auth_flow.dart';

void main() {
  setUp(() {
    AppEnvironment.debugForceTestAuthBypass = null;
  });

  tearDown(() {
    AppEnvironment.debugForceTestAuthBypass = null;
  });

  test('test authentication bypass needs an explicit debug opt-in', () {
    AppEnvironment.debugForceTestAuthBypass = false;
    expect(AppEnvironment.testAuthBypassEnabled, isFalse);

    AppEnvironment.debugForceTestAuthBypass = true;

    expect(AppEnvironment.testAuthBypassEnabled, isTrue);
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
}
