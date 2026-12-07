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

  /// A second, explicit opt-in for loading the matched seller's test data
  /// with a local test session. Keeping this separate from the login bypass
  /// means a developer cannot accidentally expose an existing seller's
  /// records merely by skipping SMS verification.
  static const String testOrderReadsDefine = 'APP_TEST_ORDER_READS';

  /// Explicitly permits mutations of the designated test seller's data. This
  /// flag has no effect unless the debug auth and test-order read flags are
  /// both enabled too.
  static const String testDataWritesDefine = 'APP_TEST_DATA_WRITES';

  static const bool _testAuthBypassFlag = bool.fromEnvironment(
    testAuthBypassDefine,
    defaultValue: false,
  );

  static const bool _testOrderReadsFlag = bool.fromEnvironment(
    testOrderReadsDefine,
    defaultValue: false,
  );

  static const bool _testDataWritesFlag = bool.fromEnvironment(
    testDataWritesDefine,
    defaultValue: false,
  );

  /// Test-only override used by unit/widget tests, which cannot inject a
  /// compile-time define. It can never enable the bypass in a release build
  /// because [kDebugMode] is checked outside it.
  @visibleForTesting
  static bool? debugForceTestAuthBypass;

  /// Test-only override for [testOrderReadsEnabled]. Like the auth override,
  /// it is still guarded by [kDebugMode].
  @visibleForTesting
  static bool? debugForceTestOrderReads;

  /// Test-only override for [testDataWritesEnabled].
  @visibleForTesting
  static bool? debugForceTestDataWrites;

  /// Whether the app should accept the fixed demo OTP instead of Firebase.
  static bool get testAuthBypassEnabled =>
      kDebugMode && (debugForceTestAuthBypass ?? _testAuthBypassFlag);

  /// Whether this debug build may load the matched test seller's existing
  /// orders and products. It does not permit a write, a Firebase token, or an
  /// arbitrary seller id supplied by the UI.
  static bool get testOrderReadsEnabled =>
      testAuthBypassEnabled &&
      (debugForceTestOrderReads ?? _testOrderReadsFlag);

  /// Whether this debug build may modify the explicitly designated seller's
  /// test records. Release builds and Firebase-OTP builds always return false.
  static bool get testDataWritesEnabled =>
      testOrderReadsEnabled &&
      (debugForceTestDataWrites ?? _testDataWritesFlag);
}
