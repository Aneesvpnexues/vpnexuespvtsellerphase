import 'dart:async';

import 'package:seller_app/services/app_environment.dart';

/// Unit and widget tests exercise production-style behavior by default.
/// The app itself defaults debug APKs to the local test environment, so tests
/// opt out globally and enable that environment only in individual cases.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  AppEnvironment.debugForceTestAuthBypass = false;
  AppEnvironment.debugForceTestOrderReads = false;
  AppEnvironment.debugForceTestDataWrites = false;
  await testMain();
}
