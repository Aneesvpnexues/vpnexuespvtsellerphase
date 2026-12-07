import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'app_storage.dart';

/// The authenticated session for the locally signed-in seller.
///
/// Session state is deliberately separate from the saved business data:
/// [endSession] removes only the session record, so logging out never deletes
/// the seller profile or the products.
///
/// [validOtp] is the fixed demo code used only when the app is built with the
/// debug test-auth bypass (see `AppEnvironment`). Production login is the
/// Firebase phone-OTP flow in `AuthFlow`; the demo code is never accepted by
/// that flow unless both debug mode and the explicit bypass define are on.
class SessionStore extends ChangeNotifier {
  SessionStore({this._storage});

  static final SessionStore instance = SessionStore();

  /// The only phone number the Login flow accepts.
  static const String validPhone = '9876543210';

  /// The only OTP the Login flow accepts.
  static const String validOtp = '123123';

  /// [method] of a session opened by the Login (OTP) flow: the seller
  /// continues straight on the home page, on this launch and on relaunch.
  static const String loginMethod = 'login';

  /// [method] of a session opened through the Sign Up form: the seller walks
  /// the onboarding steps and only reaches Home once every step is done.
  static const String signupMethod = 'signup';

  KeyValueStore? _storage;
  bool _authenticated = false;
  String _phone = '';
  String _userName = '';
  String _method = '';
  String _uid = '';
  String _localUserId = '';

  bool get isAuthenticated => _authenticated;

  /// Phone number of the signed-in seller (with country code when known).
  String get phone => _phone;

  /// Display name of the signed-in seller.
  String get userName => _userName;

  /// How the session was opened: 'signup' or 'login'.
  String get method => _method;

  /// Firebase UID recorded when the session was opened, so user-scoped
  /// lookups (products, profile, bank, KYC) still work after a relaunch even
  /// when Firebase itself has not restored its own session yet. Empty for
  /// sign-up sessions, which never create a Firebase user.
  String get uid => _uid;

  /// Non-Firebase seller scope used only by a debug test-auth session.
  ///
  /// This is the pending `seller_registrations.id` (or a legacy profile id)
  /// that product/order rows are keyed by while the demo build has no
  /// Firebase user. It is deliberately a separate field from [uid] so no
  /// screen, API or persistence record can mistake it for a Firebase UID.
  /// Empty for every normal production session.
  String get localUserId => _localUserId;

  /// Whether this is a debug test session with no Firebase identity.
  bool get isTestSession => _localUserId.trim().isNotEmpty && _uid.isEmpty;

  /// Whether [phone] + [otp] is the fixed credential pair this build accepts.
  static bool credentialsValid({required String phone, required String otp}) =>
      phone.trim() == validPhone && otp.trim() == validOtp;

  /// Whether [phone] alone is the fixed login phone number.
  static bool loginPhoneValid(String phone) =>
      phone.trim() == validPhone;

  /// Attaches persistent [storage] and restores a saved session, if any
  /// (app relaunch). Called once at boot from `main()`.
  Future<void> attachStorage(KeyValueStore storage) async {
    _storage = storage;
    final String? raw = storage.readString(StorageKeys.sessionKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final Map<String, dynamic> map =
          jsonDecode(raw) as Map<String, dynamic>;
      _authenticated = map['authenticated'] == true;
      _phone = map['phone'] as String? ?? '';
      _userName = map['userName'] as String? ?? '';
      _method = map['method'] as String? ?? '';
      _uid = map['uid'] as String? ?? '';
      _localUserId = map['localUserId'] as String? ?? '';
      notifyListeners();
    } catch (_) {
      // Corrupt session record — treat as signed out.
      _authenticated = false;
    }
  }

  /// Opens a session for the phone number [phone] and notifies listeners.
  ///
  /// [method] records how the session started ('signup' or 'login'),
  /// [userName] is the seller's display name and [uid] is the Firebase UID
  /// behind the session when one is known. An empty [uid] keeps whatever the
  /// session already recorded, so a later `startSession` call that only
  /// refreshes the display name never drops the id. The session is persisted
  /// so an app relaunch restores it.
  ///
  /// [localUserId] is only ever set by the debug test-auth bypass and is
  /// stored apart from [uid] — it is never treated as a Firebase identity.
  void startSession({
    required String phone,
    required String userName,
    required String method,
    String uid = '',
    String localUserId = '',
  }) {
    _authenticated = true;
    _phone = phone.trim();
    _userName = userName.trim();
    _method = method;
    if (uid.trim().isNotEmpty) {
      _uid = uid.trim();
    }
    if (localUserId.trim().isNotEmpty) {
      _localUserId = localUserId.trim();
    }
    notifyListeners();
    _persist();
  }

  /// Clears the active session only. Seller profiles and products are not
  /// touched — they belong to the business data, not the session.
  void endSession() {
    _authenticated = false;
    _phone = '';
    _userName = '';
    _method = '';
    _uid = '';
    _localUserId = '';
    notifyListeners();
    final KeyValueStore? storage = _storage;
    if (storage != null) {
      storage.remove(StorageKeys.sessionKey);
    }
  }

  void _persist() {
    final KeyValueStore? storage = _storage;
    if (storage == null) return;
    storage
        .writeString(
          StorageKeys.sessionKey,
          jsonEncode(<String, Object?>{
            'authenticated': _authenticated,
            'phone': _phone,
            'userName': _userName,
            'method': _method,
            'uid': _uid,
            'localUserId': _localUserId,
          }),
        )
        .ignore();
  }
}
