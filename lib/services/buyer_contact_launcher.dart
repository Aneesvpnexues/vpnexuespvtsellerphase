import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Hands the buyer's phone number to the OS dialer / SMS app.
///
/// Both schemes are handled by an external app chosen by the seller — nothing
/// here places a call or sends a message on its own. The number is taken only
/// from the selected order; no fallback contact is ever substituted.
class BuyerContactLauncher {
  const BuyerContactLauncher._();

  /// Tests replace this to capture the URI without opening an external app.
  @visibleForTesting
  static Future<bool> Function(Uri uri)? debugLauncher;

  /// Last user-facing contact error, or null when the last attempt was fine.
  /// The buyer card listens to this so a failure is shown inline without a
  /// snackbar timer.
  static final ValueNotifier<String?> lastError = ValueNotifier<String?>(null);

  /// Clears any previous error before a new contact attempt.
  static void clearError() {
    if (lastError.value != null) lastError.value = null;
  }

  /// Returns a dial-ready number, or null when the stored value is missing or
  /// malformed. Display formatting (spaces, brackets, dashes, dots) is
  /// stripped; only an optional leading `+` and 7-15 digits are accepted.
  static String? normalizePhone(String? value) {
    if (value == null) return null;
    final String compact = value.replaceAll(RegExp(r'[\s()\-.]'), '');
    if (!RegExp(r'^\+?[0-9]{7,15}$').hasMatch(compact)) return null;
    return compact;
  }

  /// Opens [uri] externally. A test hook is consulted first, so automated
  /// tests never launch a real dialer.
  static Future<bool> open(Uri uri) async {
    clearError();
    final Future<bool> Function(Uri uri)? override = debugLauncher;
    if (override != null) return override(uri);
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
