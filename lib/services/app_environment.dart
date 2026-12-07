import 'package:flutter/foundation.dart';

/// Compile-time switches that change how the app authenticates.
///
/// The test-authentication bypass exists only so a demo build can exercise
/// registration, login and the seller screens without sending real SMS. It is
/// deliberately gated twice:
///
///   * [kDebugMode] must be true — a release build can never enter it, even
///     if somebody adds the define below by mistake;
///   * `APP_TEST_AUTH_BYPASS=true` must be passed at build time, e.g.
///     `flutter run --dart-define=APP_TEST_AUTH_BYPASS=true`.
///
/// Without both, every auth path keeps using Firebase exactly as before.
class AppEnvironment {
  const AppEnvironment._();

  /// The dart-define that opts a debug build into the local OTP bypass.
  static const String testAuthBypassDefine = 'APP_TEST_AUTH_BYPASS';

  static const bool _testAuthBypassFlag = bool.fromEnvironment(
    testAuthBypassDefine,
    defaultValue: false,
  );

  /// Test-only override used by unit/widget tests, which cannot inject a
  /// compile-time define. It can never enable the bypass in a release build
  /// because [kDebugMode] is checked outside it.
  @visibleForTesting
  static bool? debugForceTestAuthBypass;

  /// Whether the app should accept the fixed demo OTP instead of Firebase.
  static bool get testAuthBypassEnabled =>
      kDebugMode && (debugForceTestAuthBypass ?? _testAuthBypassFlag);
}
