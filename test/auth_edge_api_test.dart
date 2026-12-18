import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/services/auth_flow.dart';
import 'package:seller_app/services/edge_api.dart';

void main() {
  test('EdgeApi.signOutAnonymous is safe when Firebase is not initialized', () async {
    await EdgeApi.instance.signOutAnonymous();
  });

  test('AuthFlow handles test credentials cleanly without Firebase initialized', () async {
    final AuthFlow auth = AuthFlow();
    bool codeSent = false;
    String? sendError;

    await auth.sendOtp(
      e164: '+913005557887',
      display: '+91 3005557887',
      onCodeSent: () => codeSent = true,
      onError: (String message) => sendError = message,
    );

    expect(codeSent, isTrue);
    expect(sendError, isNull);

    final String? badOtpError = await auth.verifyOtp('000000');
    expect(badOtpError, isNotNull);
    expect(auth.verified, isFalse);

    final String? okOtpError = await auth.verifyOtp('123123');
    expect(okOtpError, isNull);
    expect(auth.verified, isTrue);
    expect(auth.currentUserPhone, '+913005557887');

    await auth.signOut();
    expect(auth.verified, isFalse);
    expect(auth.currentUserPhone, isNull);
  });
}
