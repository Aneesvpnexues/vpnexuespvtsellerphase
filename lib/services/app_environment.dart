import 'package:flutter/foundation.dart';

import '../data/api_config.dart';

/// Compile-time switches that change how the app authenticates.
///
/// Debug and release builds both use the real Firebase phone-OTP flow by
/// default. The test-authentication bypass lets a build exercise registration,
/// login and seller screens without sending real SMS: a debug build opts in
/// with `APP_TEST_AUTH_BYPASS=true`, and a release APK with `APP_DEMO_BUILD=true`
/// while connected to the known test database. Production release builds without
/// the demo define never enter it.
class AppEnvironment {
  const AppEnvironment._();

  /// The dart-define that opts a debug build into the local OTP bypass.
  static const String testAuthBypassDefine = 'APP_TEST_AUTH_BYPASS';

  /// Explicitly records that a build may load the matched seller's test data.
  /// Ordinary debug builds enable it by default; the define remains available
  /// for repeatable launch and CI configuration.
  static const String testOrderReadsDefine = 'APP_TEST_ORDER_READS';

  /// Explicitly permits mutations of the matched seller's data in a test
  /// session. This flag has no effect outside a debug build or an explicit,
  /// test-database demo build.
  static const String testDataWritesDefine = 'APP_TEST_DATA_WRITES';

  /// Opts a build (including release APKs) into the demo test environment
  /// when set to true and connected to the test database.
  static const String demoBuildDefine = 'APP_DEMO_BUILD';

  /// Opts a debug build into showing the floating "+ Test order" button.
  /// Hidden in release builds and off by default in debug builds (BUG-053).
  static const String testOrderButtonDefine = 'ENABLE_TEST_ORDER_BUTTON';

  static const bool _testOrderButtonFlag = bool.fromEnvironment(
    testOrderButtonDefine,
    defaultValue: false,
  );

  @visibleForTesting
  static bool? debugForceTestOrderButton;

  static bool get testOrderButtonEnabled =>
      kDebugMode && (debugForceTestOrderButton ?? _testOrderButtonFlag);

  /// Opts a debug build into the real Firebase phone-OTP flow. Retained for
  /// builds that still pass it; it is no longer required because real OTP is
  /// the default.
  static const String useFirebaseOtpDefine = 'APP_USE_FIREBASE_OTP';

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

  static const bool _useFirebaseOtpFlag = bool.fromEnvironment(
    useFirebaseOtpDefine,
    defaultValue: false,
  );

  static const bool _demoBuildFlag = bool.fromEnvironment(
    demoBuildDefine,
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

  /// Whether the connected Supabase instance is the test database.
  static bool get isTestDatabase => isTestDatabaseUrl(ApiConfig.supabaseUrl);

  /// True when [url] points at one of the known test Supabase projects.
  /// Accepts the API instance's own URL so services can guard a request even
  /// when the app-level config has not been loaded yet (for example in tests).
  static bool isTestDatabaseUrl(String url) =>
      url.contains('josthmsndbjviwnszgml') ||
      url.contains('rqvxjqpjhvmnpzhuuhro') ||
      url.contains('localhost') ||
      url.contains('127.0.0.1');

  /// Opts a build into the test-auth bypass, which suppresses the real SMS
  /// send and accepts the fixed demo OTP. Debug builds opt in with
  /// `APP_TEST_AUTH_BYPASS=true`; release builds need `APP_DEMO_BUILD=true`
  /// and the test database.
  static bool get _explicitDemoActive =>
      _demoBuildFlag && !_useFirebaseOtpFlag && isTestDatabase;

  /// Whether the app should accept the fixed demo OTP instead of Firebase.
  static bool get testAuthBypassEnabled =>
      (kDebugMode || _explicitDemoActive) &&
      (debugForceTestAuthBypass ??
          (_testAuthBypassFlag || _explicitDemoActive));

  /// Whether this build may try existing test orders and products.
  static bool get testOrderReadsEnabled =>
      testAuthBypassEnabled &&
      (debugForceTestOrderReads ??
          (_testOrderReadsFlag || _explicitDemoActive));

  /// Whether this build may modify test records.
  static bool get testDataWritesEnabled =>
      testOrderReadsEnabled &&
      (debugForceTestDataWrites ??
          (_testDataWritesFlag || _explicitDemoActive));
}
