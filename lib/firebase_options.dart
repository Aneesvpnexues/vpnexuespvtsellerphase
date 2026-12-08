import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show kIsWeb;

/// Firebase configuration for platforms that cannot read a native config file.
///
/// Android continues to read `android/app/google-services.json` at runtime,
/// and iOS/macOS read `GoogleService-Info.plist`, so those are initialized with
/// `Firebase.initializeApp()` and no options. The **web** build has no such
/// file, which is why `Firebase.initializeApp()` used to throw
/// "FirebaseOptions cannot be null when creating the default app." — leaving
/// Firebase Auth unavailable and every phone-number check failing with
/// "Check your connection".
///
/// These values are the public web app config of the `vpnexues-otp-and-img-s`
/// Firebase project (the same project the Android app uses). They are safe to
/// ship in the client; access is controlled by Firebase Security Rules and the
/// project's authorized domains, which already include `localhost` and
/// `127.0.0.1`.
class DefaultFirebaseOptions {
  const DefaultFirebaseOptions._();

  /// The config used by `flutter run -d chrome`.
  ///
  /// `apiKey` is intentionally the project's unrestricted (Android) key: the
  /// web key used by the production site (`AIzaSyBic…`) is restricted to
  /// `vpnexues.com`, so Firebase's Identity Toolkit rejects every request from
  /// `http://localhost` with `403 Permission denied on the service` — which
  /// surfaces in the app as an OTP "error". This key belongs to the same
  /// Firebase project and is accepted from localhost and production origins.
  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyAKm-20wdYuY8xxZ2mqoPlIkfhoySZERjc',
    appId: '1:850952355071:web:eeb2e4d588a2093290e0ca',
    messagingSenderId: '850952355071',
    projectId: 'vpnexues-otp-and-img-s',
    authDomain: 'vpnexues-otp-and-img-s.firebaseapp.com',
    storageBucket: 'vpnexues-otp-and-img-s.firebasestorage.app',
  );

  /// Options to pass to `Firebase.initializeApp`, or `null` on platforms that
  /// load their config from a bundled native file.
  static FirebaseOptions? get currentPlatform => kIsWeb ? web : null;
}
