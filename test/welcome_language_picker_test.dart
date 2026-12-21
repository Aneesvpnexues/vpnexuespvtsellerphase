import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/app_storage.dart';
import 'package:seller_app/data/seller_profile_store.dart';
import 'package:seller_app/data/session_store.dart';
import 'package:seller_app/l10n/locale_service.dart';
import 'package:seller_app/main.dart';
import 'package:seller_app/screens/welcome_seller_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> bootWelcomeApp(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      StorageKeys.splashSeenKey: 'true',
    });
    final AppStorage storage = await AppStorage.create();
    await SessionStore.instance.attachStorage(storage);
    await SellerProfileStore.instance.attachStorage(storage);
    SessionStore.instance.endSession();
    SellerProfileStore.instance.reset();
    await LocaleService.instance.apply('en');

    tester.view.physicalSize = const Size(412, 917);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const SellerApp());
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Welcome screen shows globe language dropdown with Tamil, Sinhala, Malayalam, and English',
    (WidgetTester tester) async {
      await bootWelcomeApp(tester);

      expect(find.byType(WelcomeSellerScreen), findsOneWidget);
      final Finder dropdown = find.byKey(const Key('welcomeLanguageDropdown'));
      expect(dropdown, findsOneWidget);
      expect(
        find.descendant(
          of: dropdown,
          matching: find.byIcon(Icons.language_rounded),
        ),
        findsOneWidget,
      );

      await tester.tap(dropdown);
      await tester.pumpAndSettle();

      expect(find.text('தமிழ்'), findsOneWidget);
      expect(find.text('Tamil'), findsOneWidget);
      expect(find.text('සිංහල'), findsOneWidget);
      expect(find.text('Sinhala'), findsOneWidget);
      expect(find.text('മലയാളം'), findsOneWidget);
      expect(find.text('Malayalam'), findsOneWidget);
      expect(find.text('English'), findsAtLeastNWidgets(1));
    },
  );

  testWidgets(
    'Selecting a language updates LocaleService, rebuilds whole app, and persists choice',
    (WidgetTester tester) async {
      await bootWelcomeApp(tester);

      Future<void> pickLanguage(
        String code, {
        required String expectedLogin,
        required String expectedSendOtp,
      }) async {
        await tester.tap(find.byKey(const Key('welcomeLanguageDropdown')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(Key('welcomeLanguageOption_$code')));
        await tester.pumpAndSettle();

        expect(LocaleService.instance.locale.value.languageCode, code);
        expect(find.text(expectedLogin), findsOneWidget);
        expect(find.text(expectedSendOtp), findsOneWidget);

        final SharedPreferences prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(LocaleService.storageKey), code);
      }

      await pickLanguage(
        'ta',
        expectedLogin: 'உள்நுழைக',
        expectedSendOtp: 'OTP அனுப்பு',
      );
      await pickLanguage(
        'si',
        expectedLogin: 'පිවිසෙන්න',
        expectedSendOtp: 'OTP යවන්න',
      );
      await pickLanguage(
        'ml',
        expectedLogin: 'ലോഗിൻ',
        expectedSendOtp: 'OTP അയയ്ക്കുക',
      );

      // Simulate an app restart: reset in-memory locale to English, then
      // hydrate from local storage and verify Malayalam is restored.
      LocaleService.instance.locale.value = const Locale('en');
      await LocaleService.instance.hydrate();
      await tester.pumpAndSettle();

      expect(LocaleService.instance.locale.value.languageCode, 'ml');
      expect(find.text('ലോഗിൻ'), findsOneWidget);

      await pickLanguage(
        'en',
        expectedLogin: 'Login',
        expectedSendOtp: 'Send OTP',
      );
    },
  );
}
