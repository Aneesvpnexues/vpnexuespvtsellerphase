import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/services/auth_flow.dart';
import 'package:seller_app/services/edge_api.dart';

void main() {
  test('EdgeApi.signOutAnonymous is safe when Firebase is not initialized', () async {
    await EdgeApi.instance.signOutAnonymous();
  });

  test('AuthFlow reports Firebase unavailable instead of bypassing OTP', () async {
    final AuthFlow auth = AuthFlow();
    bool codeSent = false;
    String? sendError;

    await auth.sendOtp(
      e164: '+913005557887',
      display: '+91 3005557887',
      onCodeSent: () => codeSent = true,
      onError: (String message) => sendError = message,
    );

    expect(codeSent, isFalse);
    expect(sendError, isNotNull);
    expect(await auth.verifyOtp('123123'), isNotNull);
    expect(auth.verified, isFalse);

    await auth.signOut();
    expect(auth.verified, isFalse);
    expect(auth.currentUserPhone, isNull);
  });
}
