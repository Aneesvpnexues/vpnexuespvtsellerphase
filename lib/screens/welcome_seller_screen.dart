import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/country_codes.dart';
import '../data/api_error.dart';
import '../data/product_store.dart';
import '../data/seller_profile_store.dart';
import '../data/session_store.dart';
import '../data/supabase_product_api.dart';
import '../services/app_environment.dart';
import '../services/auth_flow.dart';
import '../services/edge_api.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../l10n/app_languages.dart';
import '../l10n/app_strings.dart';
import '../l10n/locale_service.dart';
import '../widgets/design_canvas.dart';
import '../widgets/inline_error.dart';
import 'location_screen.dart';
import 'otp_screen.dart';

import '../widgets/app_notice.dart';
/// "Welcome Seller!" screen — static replica of Zeplin "Android Compact - 49"
/// (project 6a8d49709e27bd8b35213d35, screen 6aad0633d41c4e26df3c1017) with
/// its Sign Up state.
///
/// Built against a 412x917 artboard. Every offset below is taken straight
/// from the design PNG, so on a matching viewport the layout renders 1:1; on
/// other sizes it scales down uniformly instead of overflowing.
///
/// The segmented Login / Sign Up control switches between the two states:
/// - Login (default): hero + phone number form. "Send OTP" first asks the
///   backend whether the number already has an account; only then is the SMS
///   sent (see [_sendOtp]). A verified login continues on the OTP screen,
///   which restores the seller's data and routes to Home or the first
///   unfinished onboarding step.
/// - Sign Up: Name + Phone only. "Create account" checks the number, then
///   verifies it with Firebase OTP (the debug test-auth build uses its demo
///   code) and only after verification stores the pending registration and
///   starts onboarding at STEP 01.
/// Both states share the terms footer.
class WelcomeSellerScreen extends StatefulWidget {
  const WelcomeSellerScreen({
    super.key,
    this.registrationChecker,
    this.registrationCreator,
  });

  @visibleForTesting
  final Future<bool> Function(String phoneE164)? registrationChecker;

  @visibleForTesting
  final Future<Map<String, dynamic>> Function({
    required String name,
    required String phoneE164,
  })?
  registrationCreator;

  static const String leafAsset = 'assets/welcome/leaf.png';
  static const String heroAsset = 'assets/welcome/hero.png';
  static const String flagAsset = 'assets/welcome/flag.png';
  static const String waveAsset = 'assets/welcome/wave.png';
  static const String sendAsset = 'assets/welcome/send.png';
  static const double designWidth = 412;
  static const double designHeight = 917;
  static const double trimTop = 0;

  @override
  State<WelcomeSellerScreen> createState() => _WelcomeSellerScreenState();
}

class _WelcomeSellerScreenState extends State<WelcomeSellerScreen> {
  bool _signUp = false;

  /// Guards the registration check + OTP dispatch on the Login tab.
  bool _sending = false;

  /// Guards "Create account" so a double tap can never insert two pending
  /// registrations.
  bool _creating = false;

  CountryCode _country = CountryCode.india;

  final GlobalKey<_PhoneBoxState> _phoneBoxKey = GlobalKey<_PhoneBoxState>();

  // Owned by the state so the parent form can validate and forward the input.
  // Each error is rendered inline (in red) inside its own field box; a field
  // shows its error after the CTA is tapped and clears it as soon as the
  // seller types again.
  String _nameError = '';
  String _phoneError = '';
  final TextEditingController _signUpName = TextEditingController();
  final TextEditingController _signUpPhone = TextEditingController();

  /// Digits waiting to be poured into the Login box the moment that tab is
  /// rebuilt (the box lives in the Login branch of the stack, so it is torn
  /// down every time the Sign Up tab is opened).
  String? _pendingLoginDigits;

  /// Login tab: carry the Sign Up field's number over before switching, so
  /// the seller never loses what they typed (both tabs show the same number).
  void _showLogin() {
    final String fromSignUp = _signUpPhone.text.replaceAll(RegExp(r'\D'), '');
    if (fromSignUp.isNotEmpty) _pendingLoginDigits = fromSignUp;
    setState(() => _signUp = false);
    _flushPendingLoginDigits();
  }

  /// Sign Up tab: carry the Login box's number over before that box is torn
  /// down, so it survives the switch (mirror of [_showLogin]).
  void _showSignUp() {
    final String fromLogin = _phoneBoxKey.currentState?.phoneDigits ?? '';
    if (fromLogin.isNotEmpty) _signUpPhone.text = fromLogin;
    setState(() => _signUp = true);
  }

  /// Writes [_pendingLoginDigits] into the Login box after the current frame
  /// — the box does not exist until the Login branch has been built.
  void _flushPendingLoginDigits() {
    final String? digits = _pendingLoginDigits;
    if (digits == null || digits.isEmpty) return;
    _pendingLoginDigits = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _phoneBoxKey.currentState?.setDigits(digits);
    });
  }

  /// Sign Up → Login for an **existing** seller: switches tabs with [digits]
  /// preserved in the Login box and explains why nothing was created.
  void _backToLogin(String digits, {required String message}) {
    _pendingLoginDigits = digits;
    setState(() {
      _creating = false;
      _signUp = false;
    });
    _flushPendingLoginDigits();
    _showError(message);
  }

  void _clearNameError() {
    if (_nameError.isNotEmpty) setState(() => _nameError = '');
  }

  void _clearPhoneError() {
    if (_phoneError.isNotEmpty) setState(() => _phoneError = '');
  }

  Future<void> _showCountryPicker() async {
    final CountryCode? selected = await showModalBottomSheet<CountryCode>(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => _CountryPickerSheet(selected: _country),
    );
    if (selected != null && mounted) {
      setState(() {
        _country = selected;
        final String digits = _signUpPhone.text.replaceAll(RegExp(r'\D'), '');
        if (digits.length > selected.maxDigits) {
          _signUpPhone.text = digits.substring(0, selected.maxDigits);
        }
        _phoneError = '';
      });
    }
  }

  Future<bool> _isRegistered(String phoneE164) async {
    final Future<bool> Function(String)? checker = widget.registrationChecker;
    if (checker != null) return checker(phoneE164);
    try {
      return await EdgeApi.instance.isRegistered(phone: phoneE164);
    } on ApiException {
      // A demo/tester build must not be blocked by a missing or unreachable
      // registration-status function; fall back to the seller profile table.
      if (!AppEnvironment.testAuthBypassEnabled) rethrow;
    } catch (_) {
      if (!AppEnvironment.testAuthBypassEnabled) rethrow;
    }
    if (!AppEnvironment.testAuthBypassEnabled) return false;
    try {
      final Map<String, dynamic>? profile = await SupabaseProductApi()
          .getProfileByPhone(phoneE164);
      if (profile != null) return true;
    } catch (_) {
      // The caller shows the connection message below.
      rethrow;
    }
    return false;
  }

  @override
  void dispose() {
    AuthFlow.instance.autoVerified = null;
    _signUpName.dispose();
    _signUpPhone.dispose();
    super.dispose();
  }

  void _showError(String message) {
    AppNotice.show(context, message);
  }

  /// Login tab: checks that the number already has an account BEFORE asking
  /// Firebase for an SMS.
  ///
  ///  * registered   -> the OTP flow continues exactly as before;
  ///  * not signed up-> no SMS is sent: the seller is told the account does
  ///                    not exist and the Sign Up tab opens with the number
  ///                    already filled in (nothing is cleared by the switch).
  ///
  /// No anonymous sign-in happens here (the Firebase project must only hold
  /// phone users); the check travels without a token and is rate limited
  /// server side. [signOutAnonymous] is still called as a safety net so a
  /// stale anonymous session left by an older build can never swallow the
  /// phone number about to be verified (`credential-already-in-use`).
  Future<void> _sendOtp() async {
    if (_sending) return;
    final String digits = _phoneBoxKey.currentState?.phoneDigits ?? '';
    if (digits.length != _country.maxDigits) {
      _showError(
        AppStrings.trOf(
          context,
          'Enter a valid {digits}-digit mobile number.',
        ).replaceAll('{digits}', _country.maxDigits.toString()),
      );
      return;
    }
    final String e164 = '${_country.dial}$digits';
    final String display = '${_country.dial} $digits';

    setState(() => _sending = true);
    try {
      final bool registered = await _isRegistered(e164);
      if (!mounted) return;
      if (!registered) {
        if (!AppEnvironment.testAuthBypassEnabled) {
          await EdgeApi.instance.signOutAnonymous();
        }
        if (!mounted) return;
        setState(() {
          _sending = false;
          _signUp = true;
          _signUpPhone.text = digits;
          _phoneError = '';
        });
        _showError(
          AppStrings.trOf(
            context,
            'Your account doesn\'t exist. Please sign up first.',
          ),
        );
        return;
      }
      if (!AppEnvironment.testAuthBypassEnabled) {
        await EdgeApi.instance.signOutAnonymous();
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _sending = false);
      if (error.message.toLowerCase().contains('not configured')) {
        // No Supabase config in this environment: skip registration check and
        // continue with the normal OTP flow.
      } else {
        _showError(error.message);
        return;
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _sending = false);
      _showError(
        AppStrings.trOf(
          context,
          'Could not check your phone number. Please check your connection and try again.',
        ),
      );
      return;
    }

    if (!mounted) return;
    AuthFlow.instance.autoVerified = _openStep01;
    await AuthFlow.instance.sendOtp(
      e164: e164,
      display: display,
      onCodeSent: () {
        // Instant verification can finish before codeSent; _openStep01 has
        // already navigated in that case.
        if (!mounted || AuthFlow.instance.verified) return;
        setState(() => _sending = false);
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => OtpScreen(phone: display)),
        );
      },
      onError: (String message) {
        if (!mounted) return;
        setState(() => _sending = false);
        _showError(message);
      },
    );
  }

  /// Android instant verification / SMS auto-retrieval: the phone is
  /// confirmed without a typed code. Open the OTP screen — its
  /// [_routeAfterVerification]-equivalent runs on mount because the code is
  /// already verified.
  void _openStep01() {
    AuthFlow.instance.autoVerified = null;
    if (!mounted) return;
    setState(() => _sending = false);
    final String digits = _phoneBoxKey.currentState?.phoneDigits ?? '';
    final String display = '${_country.dial} $digits';
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => OtpScreen(phone: display)));
  }

  /// Sign Up tab: Name + Phone only.
  ///
  /// 1. Check the number before anything else, so an existing seller is sent
  ///    back to Login instead of creating a second account.
  /// 2. Verify the number with Firebase OTP. The debug test-auth build
  ///    accepts its demo code without sending an SMS; release builds always
  ///    go through Firebase.
  /// 3. Only after verification does the OTP screen write the pending
  ///    registration row and open onboarding, so a failed/abandoned OTP never
  ///    leaves an unverified registration behind.
  Future<void> _createAccount() async {
    if (_creating) return;
    final String name = _signUpName.text.trim();
    final String digits = _signUpPhone.text.replaceAll(RegExp(r'\D'), '');
    setState(() {
      _nameError = name.isEmpty
          ? AppStrings.trOf(context, 'Enter your name')
          : '';
      _phoneError = digits.length != _country.maxDigits
          ? AppStrings.trOf(
              context,
              'Enter a valid {digits}-digit mobile number.',
            ).replaceAll('{digits}', _country.maxDigits.toString())
          : '';
    });
    if (_nameError.isNotEmpty || _phoneError.isNotEmpty) return;
    FocusScope.of(context).unfocus();

    final String e164 = '${_country.dial}$digits';
    final String display = '${_country.dial} $digits';
    setState(() => _creating = true);
    try {
      final bool registered = await _isRegistered(e164);
      if (!mounted) return;
      if (registered) {
        _backToLogin(
          digits,
          message: AppStrings.trOf(
            context,
            'This mobile number already has an account. Please use Login.',
          ),
        );
        return;
      }

      // A debug build with the explicit test-auth flag persists the same
      // pending registration a production sign-up would create, but does not
      // ask Firebase to send or verify an SMS. The separate local seller
      // scope is deliberately not a Firebase UID or verification claim.
      if (AppEnvironment.testAuthBypassEnabled) {
        await _finishDebugRegistration(
          name: name,
          phoneDigits: digits,
          phoneE164: e164,
        );
        return;
      }

      // A stale anonymous session can swallow the number about to be
      // verified (`credential-already-in-use`). The test-auth bypass never
      // creates one, so it has nothing to sign out of.
      if (!AppEnvironment.testAuthBypassEnabled) {
        await EdgeApi.instance.signOutAnonymous();
      }
      if (!mounted) return;

      void openOtp() => _openRegistrationOtp(name: name, display: display);

      AuthFlow.instance.autoVerified = openOtp;
      await AuthFlow.instance.sendOtp(
        e164: e164,
        display: display,
        onCodeSent: () {
          // Instant verification can finish before codeSent; openOtp has
          // already navigated in that case.
          if (!mounted || AuthFlow.instance.verified) return;
          openOtp();
        },
        onError: (String message) {
          if (!mounted) return;
          setState(() => _creating = false);
          _showError(message);
        },
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.statusCode == 409) {
        // A duplicate the pre-check could not see (legacy profile-only
        // account, or a race): same outcome as the check above.
        _backToLogin(digits, message: error.message);
        return;
      }

      setState(() => _creating = false);
      if (error.message.toLowerCase().contains('not configured')) {
        // No Supabase config in this environment: skip server-side registration
        // checks and let the local/auth flow continue.
        return;
      }
      _showError(error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _creating = false);
      _showError(
        AppStrings.trOf(
          context,
          'Could not check your account. Please check your connection and try again.',
        ),
      );
    }
  }

  /// Completes only the development/test registration bypass.
  ///
  /// The backend row stays `pending` with `phone_verified = false`, exactly as
  /// created by [SupabaseProductApi.createRegistration]. A future production
  /// Firebase login remains responsible for the genuine verification/link
  /// operation. The server's unique phone constraint is the final duplicate
  /// guard if two clients pass the earlier registration lookup at once.
  Future<void> _finishDebugRegistration({
    required String name,
    required String phoneDigits,
    required String phoneE164,
  }) async {
    try {
      final Map<String, dynamic> registration =
          widget.registrationCreator != null
          ? await widget.registrationCreator!(name: name, phoneE164: phoneE164)
          : await SupabaseProductApi().createRegistration(
              name: name,
              phoneE164: phoneE164,
            );
      final String registrationId = (registration['id'] ?? '')
          .toString()
          .trim();
      if (registrationId.isEmpty) {
        throw const ApiException(
          'Could not create your account. Please try again.',
        );
      }
      if (!mounted) return;

      final SellerProfileStore profile = SellerProfileStore.instance;
      profile.reset();
      profile.registrationId = registrationId;
      profile.userId = registrationId;
      profile.save(
        name: name,
        mobile: phoneE164,
        email: '',
        sellerType: profile.sellerType,
      );
      ProductStore.instance.userId = registrationId;
      SessionStore.instance.startSession(
        phone: phoneE164,
        userName: name,
        method: SessionStore.signupMethod,
        localUserId: registrationId,
      );

      setState(() => _creating = false);
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const Step01LocationScreen()),
        (Route<dynamic> route) => false,
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.statusCode == 409) {
        _backToLogin(
          phoneDigits,
          message: AppStrings.trOf(
            context,
            'This mobile number already has an account. Please use Login.',
          ),
        );
        return;
      }
      setState(() => _creating = false);
      _showError(error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _creating = false);
      _showError(
        AppStrings.trOf(
          context,
          'Could not create your account. Please check your connection and try again.',
        ),
      );
    }
  }

  /// Opens the OTP screen for a new registration. The pending registration
  /// row is written only after the code is verified (see `OtpScreen`).
  void _openRegistrationOtp({required String name, required String display}) {
    AuthFlow.instance.autoVerified = null;
    if (!mounted) return;
    setState(() => _creating = false);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OtpScreen(
          phone: display,
          isRegistration: true,
          pendingName: name,
          registrationCreator: widget.registrationCreator,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.welcomeBg,
      body: DesignCanvas(
        designWidth: WelcomeSellerScreen.designWidth,
        designHeight: WelcomeSellerScreen.designHeight,
        trimTop: WelcomeSellerScreen.trimTop,
        child: Stack(
          children: [
            const Positioned(left: 0, top: 64, child: _Leaf()),
            const Positioned(left: 0, top: 225, child: _Hero()),
            const Positioned(
              left: 0,
              right: 0,
              top: 504,
              bottom: 0,
              child: _Card(),
            ),
            const Positioned(
              left: 0,
              right: 0,
              top: 127.4,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Positioned(left: 0, top: 64, child: _Leaf()),
                  const Positioned(
                    top: 56,
                    right: 20,
                    child: _WelcomeLanguageDropdown(),
                  ),
                  const Positioned(left: 0, top: 225, child: _Hero()),
                  const Positioned(
                    left: 0,
                    right: 0,
                    top: 504,
                    bottom: 0,
                    child: _Card(),
                  ),
                  const Positioned(
                    left: 16,
                    right: 16,
                    top: 127.4,
                    child: _Title(),
                  ),
                  const Positioned(
                    left: 16,
                    right: 16,
                    top: 168.7,
                    child: _Subtitle(),
                  ),
                  const Positioned(left: 24, top: 506, child: _SegmentTrack()),
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                    left: _signUp ? 195 : 24,
                    top: 505,
                    width: 191,
                    height: 53,
                    child: _SegmentPill(),
                  ),
                  Positioned(
                    left: 24,
                    width: 191,
                    top: 524,
                    child: _SegmentLabel(AppStrings.trOf(context, 'Login'), active: !_signUp),
                  ),
                  Positioned(
                    left: 215,
                    width: 171,
                    top: 524,
                    child: _SegmentLabel(AppStrings.trOf(context, 'Sign Up'), active: _signUp),
                  ),
                  Positioned(
                    left: 24,
                    width: 191,
                    top: 506,
                    height: 53,
                    child: GestureDetector(
                      key: const Key('welcomeTabLogin'),
                      behavior: HitTestBehavior.opaque,
                      onTap: _signUp ? _showLogin : null,
                      child: const SizedBox.expand(),
                    ),
                  ),
                  Positioned(
                    left: 215,
                    width: 171,
                    top: 506,
                    height: 53,
                    child: GestureDetector(
                      key: const Key('welcomeTabSignUp'),
                      behavior: HitTestBehavior.opaque,
                      onTap: _signUp ? null : _showSignUp,
                      child: const SizedBox.expand(),
                    ),
                  ),
                  if (_signUp) ...[
                    Positioned(
                      left: 24,
                      top: 574,
                      child: _SignUpField(
                        hint: AppStrings.trOf(context, 'Name'),
                        controller: _signUpName,
                        errorText: _nameError,
                        onInputChanged: _clearNameError,
                        textInputAction: TextInputAction.next,
                      ),
                    ),
                    Positioned(
                      left: 24,
                      top: 644,
                      child: _SignUpField(
                        hint: AppStrings.trOf(context, 'Phone Number'),
                        controller: _signUpPhone,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        errorText: _phoneError,
                        onInputChanged: _clearPhoneError,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _createAccount(),
                      ),
                    ),
                    Positioned(
                      left: 24,
                      top: 714,
                      child: _CreateAccountButton(
                        loading: _creating,
                        onTap: _createAccount,
                      ),
                    ),
                  ] else ...[
                    const Positioned(
                      left: 24,
                      right: 24,
                      top: 587.8,
                      child: _WelcomeBack(),
                    ),
                    // const Positioned(left: 166, top: 579, child: _Wave()),
                    const Positioned(
                      left: 24,
                      right: 24,
                      top: 612.3,
                      child: _PhoneHint(),
                    ),
                    const Positioned(
                      left: 24,
                      top: 656.5,
                      child: _PhoneLabel(),
                    ),
                    const Positioned(left: 24, top: 684, child: _FieldBox()),
                    Positioned(
                      left: 24,
                      top: 684,
                      width: 83,
                      height: 54,
                      child: Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _country.isIndia
                                ? const _Flag()
                                : Text(
                                    _country.flag,
                                    style: const TextStyle(fontSize: 14),
                                  ),
                            const SizedBox(width: 5),
                            _DialCode(_country.dial),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 24,
                      top: 684,
                      width: 83,
                      height: 54,
                      child: GestureDetector(
                        key: const Key('countryPicker'),
                        behavior: HitTestBehavior.opaque,
                        onTap: _showCountryPicker,
                        child: const SizedBox.expand(),
                      ),
                    ),
                    Positioned(
                      left: 112,
                      top: 684,
                      child: _PhoneBox(
                        key: _phoneBoxKey,
                        maxLength: _country.maxDigits,
                      ),
                    ),
                    Positioned(
                      left: 24,
                      top: 749,
                      child: _SendOtpButton(
                        loading: _sending,
                        onTap: _sendOtp,
                      ),
                    ),
                  ],
                  const Positioned(
                    left: 16,
                    right: 16,
                    top: 859,
                    child: _Footer(),
                  ),
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: _country.maxDigits,
                  errorText: _phoneError,
                  onInputChanged: _clearPhoneError,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _createAccount(),
                ),
              ),
              Positioned(
                left: 24,
                top: 714,
                child: _CreateAccountButton(
                  loading: _creating,
                  onTap: _createAccount,
                ),
              ),
            ] else ...[
              const Positioned(
                left: 24,
                right: 24,
                top: 587.8,
                child: _WelcomeBack(),
              ),
              // const Positioned(left: 166, top: 579, child: _Wave()),
              const Positioned(
                left: 24,
                right: 24,
                top: 612.3,
                child: _PhoneHint(),
              ),
              const Positioned(left: 24, top: 656.5, child: _PhoneLabel()),
              const Positioned(left: 24, top: 684, child: _FieldBox()),
              Positioned(
                left: 24,
                top: 684,
                width: 83,
                height: 54,
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _country.isIndia
                          ? const _Flag()
                          : Text(
                              _country.flag,
                              style: const TextStyle(fontSize: 14),
                            ),
                      const SizedBox(width: 5),
                      _DialCode(_country.dial),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 24,
                top: 684,
                width: 83,
                height: 54,
                child: GestureDetector(
                  key: const Key('countryPicker'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _showCountryPicker,
                  child: const SizedBox.expand(),
                ),
              ),
              Positioned(
                left: 112,
                top: 684,
                child: _PhoneBox(
                  key: _phoneBoxKey,
                  maxLength: _country.maxDigits,
                ),
              ),
              Positioned(
                left: 24,
                top: 749,
                child: _SendOtpButton(loading: _sending, onTap: _sendOtp),
              ),
            ],
            const Positioned(left: 0, right: 0, top: 859, child: _Footer()),
          ],
        ),
      ),
    );
  }
}

class _Leaf extends StatelessWidget {
  const _Leaf();

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      WelcomeSellerScreen.leafAsset,
      width: 73,
      height: 70,
      fit: BoxFit.fill,
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      WelcomeSellerScreen.heroAsset,
      width: 412,
      height: 279,
      fit: BoxFit.fill,
    );
  }
}

class _Card extends StatelessWidget {
  const _Card();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(color: AppColors.surface);
  }
}

class _Title extends StatelessWidget {
  const _Title();

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.center,
      child: RichText(
        textAlign: TextAlign.center,
        text: TextSpan(
          style: AppTextStyles.welcomeTitle,
          children: [
            TextSpan(text: AppStrings.trOf(context, 'Welcome ')),
            TextSpan(
              text: AppStrings.trOf(context, 'Seller!'),
              style: TextStyle(color: AppColors.sellerGreen),
            ),
          ],
        ),
      ),
    );
  }
}

class _Subtitle extends StatelessWidget {
  const _Subtitle();

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.center,
      child: Text(
        AppStrings.trOf(context, 'Let\u2019s grow together.\nSell fresh. Reach further.'),
        textAlign: TextAlign.center,
        style: AppTextStyles.welcomeSubtitle,
      ),
    );
  }
}

class _SegmentTrack extends StatelessWidget {
  const _SegmentTrack();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 362,
      height: 52,
      decoration: const BoxDecoration(
        color: AppColors.fieldFill,
        borderRadius: BorderRadius.all(Radius.circular(26)),
      ),
    );
  }
}

class _SegmentPill extends StatelessWidget {
  const _SegmentPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.all(Radius.circular(26.5)),
        boxShadow: [
          BoxShadow(
            color: Color(0x2E000000),
            blurRadius: 12,
            offset: Offset(0, 5),
          ),
        ],
      ),
    );
  }
}

class _SegmentLabel extends StatelessWidget {
  const _SegmentLabel(this.label, {required this.active});

  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: AppTextStyles.segmentLabel.copyWith(
            color: active ? AppColors.surface : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _WelcomeBack extends StatelessWidget {
  const _WelcomeBack();

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        AppStrings.trOf(context, 'Welcome back 👋'),
        style: AppTextStyles.welcomeBack,
      ),
    );
  }
}

// class _Wave extends StatelessWidget {
//   const _Wave();

//   @override
//   // Widget build(BuildContext context) {
//   //   return Image.asset(
//   //     WelcomeSellerScreen.waveAsset,
//   //     width: 28,
//   //     height: 28,
//   //     fit: BoxFit.fill,
//   //   );
//   // }
// }

class _PhoneHint extends StatelessWidget {
  const _PhoneHint();

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        AppStrings.trOf(context, 'Enter your phone number to proceed'),
        style: AppTextStyles.phoneHint,
      ),
    );
  }
}

class _PhoneLabel extends StatelessWidget {
  const _PhoneLabel();

  @override
  Widget build(BuildContext context) {
    return Text(
      AppStrings.trOf(context, 'Phone Number'),
      style: AppTextStyles.phoneLabel,
    );
  }
}

class _FieldBox extends StatelessWidget {
  const _FieldBox();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 83,
      height: 54,
      decoration: const BoxDecoration(
        color: AppColors.fieldFill,
        border: Border.fromBorderSide(
          BorderSide(color: AppColors.fieldBorder, width: 1),
        ),
        borderRadius: BorderRadius.all(Radius.circular(27)),
      ),
    );
  }
}

class _Flag extends StatelessWidget {
  const _Flag();

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      WelcomeSellerScreen.flagAsset,
      width: 23,
      height: 16,
      fit: BoxFit.fill,
    );
  }
}

class _DialCode extends StatelessWidget {
  const _DialCode(this.code);

  final String code;

  @override
  Widget build(BuildContext context) {
    return Text(code, style: AppTextStyles.dialCode);
  }
}

/// Redesigned phone input: pill-shaped box with a "Mobile number"
/// placeholder, numeric-only entry and a [maxLength] that follows the
/// selected country's dial code (truncating any longer number when the
/// country changes).
class _PhoneBox extends StatefulWidget {
  const _PhoneBox({super.key, required this.maxLength});

  final int maxLength;

  @override
  State<_PhoneBox> createState() => _PhoneBoxState();
}

class _PhoneBoxState extends State<_PhoneBox> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  /// Digits-only phone number entered by the user.
  String get phoneDigits => _controller.text.replaceAll(RegExp(r'\D'), '');

  /// Replaces the field's content with [digits] — used when the number typed
  /// on the other tab is carried over so switching tabs never loses it.
  void setDigits(String digits) {
    if (digits == _controller.text) return;
    _controller.text = digits;
  }

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
  }

  void _onChanged() => setState(() {});

  @override
  void didUpdateWidget(covariant _PhoneBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.maxLength != oldWidget.maxLength &&
        _controller.text.length > widget.maxLength) {
      _controller.text = _controller.text.substring(0, widget.maxLength);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 277,
      height: 54,
      decoration: const BoxDecoration(
        color: AppColors.fieldFill,
        border: Border.fromBorderSide(
          BorderSide(color: AppColors.fieldBorder, width: 1),
        ),
        borderRadius: BorderRadius.all(Radius.circular(27)),
      ),
      child: TextField(
        controller: _controller,
        focusNode: _focusNode,
        maxLength: widget.maxLength,
        keyboardType: TextInputType.phone,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        textAlignVertical: TextAlignVertical.center,
        style: const TextStyle(color: AppColors.textPrimary, fontSize: 16),
        cursorColor: AppColors.inputCaret,
        cursorWidth: 2,
        decoration: InputDecoration(
          hintText: AppStrings.trOf(context, 'Mobile number'),
          hintStyle: AppTextStyles.signUpField,
          counterText: '',
          border: InputBorder.none,
          filled: false,
          isDense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 17),
        ),
      ),
    );
  }
}

class _SendOtpButton extends StatelessWidget {
  const _SendOtpButton({required this.onTap, this.loading = false});

  final VoidCallback onTap;

  /// While Firebase is sending the SMS the label swaps for a spinner and
  /// taps are ignored.
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: loading ? null : onTap,
      child: Container(
        width: 364,
        height: 52,
        padding: const EdgeInsets.only(right: 6),
        decoration: const BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.all(Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: Color(0x2E000000),
              blurRadius: 12,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: Center(
          child: loading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.surface,
                  ),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          AppStrings.trOf(context, 'Send OTP'),
                          style: AppTextStyles.sendOtp,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    const _SendIcon(),
                  ],
                ),
        ),
      ),
    );
  }
}

class _SendIcon extends StatelessWidget {
  const _SendIcon();

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      WelcomeSellerScreen.sendAsset,
      width: 22,
      height: 22,
      fit: BoxFit.fill,
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    return RichText(
      textAlign: TextAlign.center,
      text: TextSpan(
        style: AppTextStyles.footer,
        children: [
          TextSpan(
            text: AppStrings.trOf(context, 'By continuing, you agree to '),
          ),
          TextSpan(
            text: AppStrings.trOf(context, 'Terms & Privacy Policy.'),
            style: AppTextStyles.footerLink,
          ),
        ],
      ),
    );
  }
}

/// Sign Up state: input box styled like the login fields (same fill, border
/// and radius) holding a typeable [TextFormField] with a gray placeholder.
///
/// When [errorText] is set (after "Create account" found the form invalid)
/// the red message is drawn inside the box, under the input line, so the
/// layout does not shift; [onInputChanged] lets the parent clear it as soon
/// as the seller types again.
class _SignUpField extends StatefulWidget {
  const _SignUpField({
    required this.hint,
    required this.controller,
    this.keyboardType,
    this.errorText = '',
    this.onInputChanged,
    this.textInputAction,
    this.onFieldSubmitted,
    this.inputFormatters,
    this.prefix,
    this.maxLength,
  });

  final String hint;

  /// Owned by the parent form so "Create account" can read the value.
  final TextEditingController controller;
  final TextInputType? keyboardType;

  /// Validation message drawn inside the box; empty means no error.
  final String errorText;
  final VoidCallback? onInputChanged;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onFieldSubmitted;
  final List<TextInputFormatter>? inputFormatters;
  final Widget? prefix;
  final int? maxLength;

  @override
  State<_SignUpField> createState() => _SignUpFieldState();
}

class _SignUpFieldState extends State<_SignUpField> {
  void _onChanged() {
    setState(() {});
    widget.onInputChanged?.call();
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant _SignUpField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onChanged);
      widget.controller.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool hasError = widget.errorText.isNotEmpty;
    return Container(
      width: 364,
      height: 54,
      decoration: const BoxDecoration(
        color: AppColors.fieldFill,
        border: Border.fromBorderSide(
          BorderSide(color: AppColors.fieldBorder, width: 1),
        ),
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Row(
              children: [
                if (widget.prefix != null) widget.prefix!,
                Expanded(
                  child: TextFormField(
                    controller: widget.controller,
                    keyboardType: widget.keyboardType,
                    inputFormatters: widget.inputFormatters,
                    maxLength: widget.maxLength,
                    textInputAction: widget.textInputAction,
                    onFieldSubmitted: widget.onFieldSubmitted,
                    // Ensures scrolling reveals the active field as well as
                    // the "Create account" button at the bottom of the form.
                    scrollPadding: const EdgeInsets.only(bottom: 310),
                    textAlignVertical: TextAlignVertical.center,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w400,
                      color: AppColors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: widget.hint,
                      hintStyle: AppTextStyles.signUpField,
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: widget.prefix == null ? 20 : 0,
                        vertical: hasError ? 4 : 17,
                      ),
                      counterText: '',
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (hasError)
            Padding(
              padding: const EdgeInsets.only(left: 20, bottom: 7),
              child: InlineErrorText(widget.errorText, maxLines: 1),
            ),
        ],
      ),
    );
  }
}

class _CreateAccountButton extends StatelessWidget {
  const _CreateAccountButton({required this.onTap, this.loading = false});

  final VoidCallback onTap;

  /// While the registration is being saved on the server the label swaps for
  /// a spinner and taps are ignored, so a double tap can never create two
  /// accounts.
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: loading ? null : onTap,
      child: Container(
        width: 364,
        height: 52,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.all(Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: Color(0x2E000000),
              blurRadius: 12,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: loading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.surface,
                ),
              )
            : Text(
                AppStrings.trOf(context, 'Create account'),
                style: AppTextStyles.sendOtp,
              ),
      ),
    );
  }
}

/// Redesigned "Select country" popup: a tall bottom sheet with a search
/// field that filters the full [kCountryCodes] list (name, ISO code or dial
/// code) and scrolls through every entry.
class _CountryPickerSheet extends StatefulWidget {
  const _CountryPickerSheet({required this.selected});

  final CountryCode selected;

  @override
  State<_CountryPickerSheet> createState() => _CountryPickerSheetState();
}

class _CountryPickerSheetState extends State<_CountryPickerSheet> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  List<CountryCode> get _results {
    if (_query.isEmpty) return kCountryCodes;
    final query = _query.toLowerCase();
    return [
      for (final country in kCountryCodes)
        if (country.name.toLowerCase().contains(query) ||
            country.iso.toLowerCase().contains(query) ||
            country.dial.contains(query))
          country,
    ];
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(24, 20, 24, 12),
            child: Text(
              AppStrings.trOf(context, 'Select country'),
              style: AppTextStyles.welcomeBack,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: TextField(
              key: const Key('countrySearch'),
              controller: _search,
              onChanged: (value) => setState(() => _query = value),
              style: const TextStyle(
                fontSize: 16,
                color: AppColors.textPrimary,
              ),
              cursorColor: AppColors.inputCaret,
              decoration: InputDecoration(
                hintText: AppStrings.trOf(context, 'Search country or code'),
                hintStyle: AppTextStyles.signUpField,
                prefixIcon: const Icon(
                  Icons.search,
                  size: 20,
                  color: AppColors.hintGray,
                ),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        key: const Key('countrySearchClear'),
                        icon: const Icon(
                          Icons.close,
                          size: 18,
                          color: AppColors.hintGray,
                        ),
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                      ),
                filled: true,
                fillColor: AppColors.fieldFill,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(20)),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: results.isEmpty
                ? Center(
                    child: Text(
                      AppStrings.trOf(context, 'No country found'),
                      style: AppTextStyles.phoneHint,
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.only(top: 4, bottom: 12),
                    itemCount: results.length,
                    separatorBuilder: (_, _) => const Divider(
                      height: 1,
                      indent: 64,
                      color: AppColors.fieldBorder,
                    ),
                    itemBuilder: (context, index) {
                      final country = results[index];
                      return _CountryRow(
                        country: country,
                        selected: country.iso == widget.selected.iso,
                        onTap: () => Navigator.of(context).pop(country),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// One row in the "Select country" bottom sheet.
class _CountryRow extends StatelessWidget {
  const _CountryRow({
    required this.country,
    required this.selected,
    required this.onTap,
  });

  final CountryCode country;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Uniform rectangular emoji flags for every row (the design's wavy
    // flag.png ribbon reads as broken at list size).
    final Widget flag = Text(
      country.flag,
      style: const TextStyle(fontSize: 18),
    );

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        child: Row(
          children: [
            SizedBox(width: 24, height: 18, child: Center(child: flag)),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                country.name,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w400,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (selected) ...[
              const Icon(Icons.check, size: 18, color: AppColors.primary),
              const SizedBox(width: 8),
            ],
            Text(country.dial, style: AppTextStyles.dialCode),
          ],
        ),
      ),
    );
  }
}

class _WelcomeLanguageOption {
  const _WelcomeLanguageOption({
    required this.code,
    required this.nativeName,
    required this.englishName,
    required this.flagAsset,
  });

  final String code;
  final String nativeName;
  final String englishName;
  final String flagAsset;
}

const List<_WelcomeLanguageOption> _welcomeLanguages = <_WelcomeLanguageOption>[
  _WelcomeLanguageOption(
    code: 'ta',
    nativeName: 'தமிழ்',
    englishName: 'Tamil',
    flagAsset: 'assets/language/in.png',
  ),
  _WelcomeLanguageOption(
    code: 'si',
    nativeName: 'සිංහල',
    englishName: 'Sinhala',
    flagAsset: 'assets/language/lk.png',
  ),
  _WelcomeLanguageOption(
    code: 'ml',
    nativeName: 'മലയാളം',
    englishName: 'Malayalam',
    flagAsset: 'assets/language/in.png',
  ),
  _WelcomeLanguageOption(
    code: 'en',
    nativeName: 'English',
    englishName: 'English',
    flagAsset: 'assets/language/gb.png',
  ),
];

/// Top-right globe / language dropdown on the Welcome/Login screen.
class _WelcomeLanguageDropdown extends StatelessWidget {
  const _WelcomeLanguageDropdown();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: LocaleService.instance.locale,
      builder: (context, locale, _) {
        final String activeCode = locale.languageCode;
        final String currentLabel =
            AppLanguages.nativeNames[activeCode] ?? 'English';

        return PopupMenuButton<String>(
          key: const Key('welcomeLanguageDropdown'),
          tooltip: AppStrings.trOf(context, 'Language'),
          initialValue: _welcomeLanguages.any((o) => o.code == activeCode)
              ? activeCode
              : null,
          offset: const Offset(0, 40),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          color: AppColors.surface,
          onSelected: (String code) {
            LocaleService.instance.apply(code);
          },
          itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
            for (final _WelcomeLanguageOption option in _welcomeLanguages)
              PopupMenuItem<String>(
                key: Key('welcomeLanguageOption_${option.code}'),
                value: option.code,
                child: Row(
                  children: <Widget>[
                    ClipOval(
                      child: Image.asset(
                        option.flagAsset,
                        width: 22,
                        height: 22,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            option.nativeName,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: option.code == activeCode
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          if (option.englishName != option.nativeName)
                            Text(
                              option.englishName,
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.subtitleGray,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (option.code == activeCode)
                      const Icon(
                        Icons.check_rounded,
                        size: 18,
                        color: AppColors.primary,
                      ),
                  ],
                ),
              ),
          ],
          child: Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(17),
              border: Border.all(color: AppColors.fieldBorder),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x14000000),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.language_rounded,
                  size: 16,
                  color: AppColors.darkGreen,
                ),
                const SizedBox(width: 6),
                Text(
                  currentLabel,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 2),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 16,
                  color: AppColors.hintGray,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
