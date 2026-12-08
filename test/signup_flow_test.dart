import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/app_storage.dart';
import 'package:seller_app/data/seller_profile_store.dart';
import 'package:seller_app/data/session_store.dart';
import 'package:seller_app/screens/business_details_screen.dart';
import 'package:seller_app/screens/location_screen.dart';
import 'package:seller_app/screens/otp_screen.dart';
import 'package:seller_app/screens/welcome_seller_screen.dart';
import 'package:seller_app/services/app_environment.dart';
import 'package:seller_app/services/auth_flow.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthFlow extends AuthFlow {
  int sendAttempts = 0;

  @override
  Future<void> sendOtp({
    required String e164,
    required String display,
    required void Function() onCodeSent,
    required void Function(String message) onError,
    bool resend = false,
  }) async {
    sendAttempts++;
    onCodeSent();
  }
}

void main() {
  setUp(() async {
    AuthFlow.debugOverride = null;
    AppEnvironment.debugForceTestAuthBypass = false;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AppStorage storage = await AppStorage.create();
    await SessionStore.instance.attachStorage(storage);
    await SellerProfileStore.instance.attachStorage(storage);
    SessionStore.instance.endSession();
    SellerProfileStore.instance.reset();
  });

  tearDown(() {
    AuthFlow.debugOverride = null;
    AppEnvironment.debugForceTestAuthBypass = false;
    SessionStore.instance.endSession();
    SellerProfileStore.instance.reset();
  });

  Future<void> pumpPhone(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(412, 917);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: home));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'debug signup persists once and starts onboarding without requesting OTP',
    (WidgetTester tester) async {
      String? checkedPhone;
      String? createdPhone;
      String? createdName;
      int registrationCreates = 0;
      final _FakeAuthFlow auth = _FakeAuthFlow();
      AuthFlow.debugOverride = auth;
      AppEnvironment.debugForceTestAuthBypass = true;

      await pumpPhone(
        tester,
        WelcomeSellerScreen(
          registrationChecker: (String phone) async {
            checkedPhone = phone;
            return false;
          },
          registrationCreator:
              ({required String name, required String phoneE164}) async {
                registrationCreates++;
                createdName = name;
                createdPhone = phoneE164;
                return <String, dynamic>{'id': 'pending-registration-id'};
              },
        ),
      );

      await tester.tap(find.byKey(const Key('welcomeTabSignUp')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(0), 'Test Seller');
      await tester.tap(find.byKey(const Key('signupCountryPicker')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('countrySearch')),
        'Sri Lanka',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sri Lanka').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(1), '77123456');
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();

      expect(checkedPhone, isNull);
      expect(find.text('Enter a valid 9-digit mobile number.'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).at(1), '771234567');
      await tester.tap(find.text('Create account'));
      await tester.pump();
      await tester.pump();

      expect(checkedPhone, '+94771234567');
      expect(createdPhone, '+94771234567');
      expect(createdName, 'Test Seller');
      expect(registrationCreates, 1);
      expect(auth.sendAttempts, 0);
      expect(find.byType(OtpScreen), findsNothing);
      expect(find.byType(Step01LocationScreen), findsOneWidget);
      expect(SessionStore.instance.isAuthenticated, isTrue);
      expect(SessionStore.instance.method, SessionStore.signupMethod);
      expect(SessionStore.instance.userName, 'Test Seller');
      expect(SessionStore.instance.phone, '+94771234567');
      expect(SessionStore.instance.uid, isEmpty);
      expect(SessionStore.instance.localUserId, 'pending-registration-id');
      expect(SessionStore.instance.isTestSession, isTrue);
    },
  );

  testWidgets('debug login shows the configured local OTP indication', (
    WidgetTester tester,
  ) async {
    AppEnvironment.debugForceTestAuthBypass = true;

    await tester.pumpWidget(
      const MaterialApp(home: OtpScreen(phone: '+91 3005557887')),
    );
    await tester.pump();

    expect(find.byKey(const Key('demoOtpBanner')), findsOneWidget);
    expect(
      find.textContaining(SessionStore.validOtp),
      findsOneWidget,
    );
  });

  testWidgets('Step 3 prefills name and phone from signup session', (
    WidgetTester tester,
  ) async {
    SellerProfileStore.instance.save(
      name: 'Local Seller',
      mobile: '+91 1111111111',
      email: '',
      sellerType: SellerProfileStore.instance.sellerType,
    );
    SessionStore.instance.startSession(
      phone: '+94 771234567',
      userName: 'Registered Seller',
      method: SessionStore.signupMethod,
    );

    await pumpPhone(tester, const Step03BusinessDetailsScreen());

    final List<TextField> fields = tester
        .widgetList<TextField>(find.byType(TextField))
        .toList();
    expect(fields[0].controller?.text, 'Registered Seller');
    expect(fields[2].controller?.text, '+94 771234567');
  });
}
