import 'package:flutter/material.dart';

import '../data/api_error.dart';
import '../data/seller_profile_store.dart';
import '../data/session_store.dart';
import '../data/supabase_product_api.dart';
import '../l10n/app_strings.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/artboard.dart';
import '../widgets/continue_button.dart';
import 'bank_detaile.dart';
import 'location_confirm_screen.dart';
import 'seller_home_screen.dart';
import 'verify_detaile.dart';

import '../widgets/app_notice.dart';
/// "STEP 03 — Tell us about your business" — static replica of Zeplin
/// "Android Compact - 88" (project 6a8d49709e27bd8b35213d35,
/// screen 6ad1adb0eb1c415e3347477b).
///
/// Built against a 412x917 artboard. Every offset below is taken straight from
/// the design PNG, so on a matching viewport the layout renders 1:1; on other
/// sizes the [Artboard] scales by width (capped at 1.5x) and scrolls vertically
/// instead of overflowing, so the keyboard never covers the focused field. All
/// five rows are editable; the Continue button stays inert until every field
/// has a value and then opens [VerifyDetaileScreen].
class Step03BusinessDetailsScreen extends StatefulWidget {
  const Step03BusinessDetailsScreen({super.key, this.profileSaver});

  /// Persists the profile. Defaults to [SupabaseProductApi.saveSellerProfile].
  final SellerProfileSaver? profileSaver;

  /// Fallback for tests that reach this screen through a navigation chain
  /// (Step01 -> Step02 -> Step03) and cannot inject the saver themselves.
  @visibleForTesting
  static SellerProfileSaver? debugProfileSaver;

  static const String leavesAsset = 'assets/step03/leaves.png';
  static const double designWidth = 412;
  static const double designHeight = 917;

  @override
  State<Step03BusinessDetailsScreen> createState() =>
      _Step03BusinessDetailsScreenState();
}

class _Step03BusinessDetailsScreenState
    extends State<Step03BusinessDetailsScreen> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _business = TextEditingController();
  final TextEditingController _phone = TextEditingController(
    text: SellerProfileStore.instance.mobile,
  );
  final TextEditingController _location = TextEditingController();
  final TextEditingController _address = TextEditingController();

  bool get _allFilled =>
      _name.text.trim().isNotEmpty &&
      _business.text.trim().isNotEmpty &&
      _phone.text.trim().isNotEmpty &&
      _location.text.trim().isNotEmpty &&
      _address.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    final SellerProfileStore store = SellerProfileStore.instance;
    final SessionStore session = SessionStore.instance;
    _name.text = session.userName.trim().isNotEmpty
        ? session.userName
        : store.name;
    _phone.text = session.phone.trim().isNotEmpty
        ? session.phone
        : store.mobile;
    _seedLocationFromStore();
    for (final controller in _controllers) {
      controller.addListener(_onChanged);
    }
  }

  /// The STEP 01 location-confirm map and this field share one source of
  /// truth ([SellerProfileStore]); seed from whatever the seller picked.
  void _seedLocationFromStore() {
    final SellerProfileStore store = SellerProfileStore.instance;
    _location.text =
        store.pickedLocation.isNotEmpty
            ? store.pickedLocation
            : (store.businessLocation.isNotEmpty
                ? store.businessLocation
                : 'Salem, Tamil Nadu');
    // The detail line lives in businessAddress/pickedAddress — seed it too,
    // otherwise Continue would overwrite a saved address with an empty field.
    if (_address.text.trim().isEmpty) {
      _address.text = store.pickedAddress.isNotEmpty
          ? store.pickedAddress
          : store.businessAddress;
    }
  }

  /// "Change" next to Business Location: open the map screen directly and
  /// refresh the field with whatever the seller picks there.
  Future<void> _openLocationMap() async {
    FocusScope.of(context).unfocus();
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const LocationConfirmScreen()),
    );
    if (!mounted) return;
    _seedLocationFromStore();
  }

  Iterable<TextEditingController> get _controllers => [
    _name,
    _business,
    _phone,
    _location,
    _address,
  ];

  void _onChanged() => setState(() {});

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.removeListener(_onChanged);
      controller.dispose();
    }
    super.dispose();
  }

  bool _saving = false;

  Future<void> _openVerifyDetails() async {
    if (!_allFilled || _saving) return;
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() => _saving = true);

    final SellerProfileSaver save = widget.profileSaver ??
        Step03BusinessDetailsScreen.debugProfileSaver ??
        _saveToSupabase;
    try {
      await save(
        name: _name.text.trim(),
        mobile: _phone.text.trim(),
        sellerType: SellerProfileStore.instance.sellerType.dbValue,
        businessName: _business.text.trim(),
        businessLocation: _location.text.trim(),
        businessAddress: _address.text.trim(),
      );
    } on ApiException catch (error) {
      // The save did not happen: stay on this step and show the server's
      // real message. Nothing is marked complete and no success is faked.
      if (!mounted) return;
      setState(() => _saving = false);
      AppNotice.show(context, error.message);
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppNotice.show(context, AppStrings.trOf(context, 'Could not save business profile. Please try again.'));
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);

    final SellerProfileStore profile = SellerProfileStore.instance;
    profile.saveBusinessDetails(
      name: _name.text.trim(),
      business: _business.text.trim(),
      phone: _phone.text.trim(),
      location: _location.text.trim(),
      address: _address.text.trim(),
      farmSize: '',
    );

    // The profile section just completed successfully. Keep the existing
    // bank/KYC flags so a seller who already finished them is not sent
    // through those pages again.
    profile.setCompletion(
      profileComplete: true,
      bankComplete: profile.bankComplete,
      verificationComplete: profile.verificationComplete,
      personalComplete: profile.personalComplete,
    );

    if (!mounted) return;

    // Forward flow: Location Confirm -> Seller Type -> Business Details -> Verify (KYC) -> Bank -> Home
    if (profile.verificationComplete && profile.bankComplete) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const SellerHomeScreen()),
        (Route<dynamic> route) => false,
      );
      return;
    }

    if (!profile.verificationComplete) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const VerifyDetaileScreen()),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const BankDetaileScreen()),
    );
  }

  static Future<String> _saveToSupabase({
    required String name,
    required String mobile,
    required String sellerType,
    required String businessName,
    required String businessLocation,
    required String businessAddress,
  }) {
    return SupabaseProductApi().saveSellerProfile(
      name: name,
      mobile: mobile,
      sellerType: sellerType,
      businessName: businessName,
      businessLocation: businessLocation,
      businessAddress: businessAddress,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isTa = Localizations.localeOf(context).languageCode == 'ta';
    final double taShift = isTa ? 70.0 : 0.0;
    return Scaffold(
      backgroundColor: AppColors.stepPageBg,
      body: Stack(
        children: [
          Artboard(
            designWidth: Step03BusinessDetailsScreen.designWidth,
            designHeight: Step03BusinessDetailsScreen.designHeight + taShift,
            keyboardBottomInset: ContinueButton.keyboardInset,
            child: Stack(
              children: [
                Positioned(left: 200, top: 0, child: _Leaves()),
                Positioned(left: 22, top: 105.63, child: _StepLabel()),
                Positioned(left: 25, top: 139, child: _ProgressTrack()),
                if (Localizations.localeOf(context).languageCode == 'ta')
                  Positioned(
                    left: 22, right: 22, top: 162.33,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(AppStrings.trOf(context, 'Tell us about your business'), style: AppTextStyles.headingLarge.copyWith(height: 1.15), softWrap: true),
                        const SizedBox(height: 12),
                        Text(AppStrings.trOf(context, "Let's create your profile"), style: AppTextStyles.stepSubtitleAlt, softWrap: true),
                        const SizedBox(height: 20),
                        Wrap(
                          spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(AppStrings.trOf(context, 'Business Details'), style: AppTextStyles.sectionTitle),
                            _PillNote(),
                          ],
                        ),
                      ],
                    ),
                  )
                else ...[
                  Positioned(left: 22, right: 22, top: 162.33, child: Text(AppStrings.trOf(context, 'Tell us about your business'), style: AppTextStyles.headingLarge.copyWith(height: 1.15), softWrap: true)),
                  Positioned(left: 22, top: 248.2, child: _Subtitle()),
                  Positioned(left: 22, right: 24, top: 326, child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [const Expanded(child: _SectionTitle()), const SizedBox(width: 8), _PillNote()])),
                ],
                // Field rows.
                Positioned(left: 22, top: 380.5 + taShift, child: _TileName()),
                Positioned(left: 43, top: 419.5 + taShift, child: _Connector1()),
                Positioned(left: 89, top: 438 + taShift, child: _Divider1()),
                Positioned(left: 89, top: 383.8 + taShift, child: _LabelName()),
                Positioned(
                  left: 89,
                  top: 405.04 + taShift,
                  child: _FieldInput(
                    fieldKey: const Key('businessName'),
                    width: 299,
                    controller: _name,
                    hint: AppStrings.trOf(context, 'Enter your name..'),
                  ),
                ),
                Positioned(left: 22, top: 457.5 + taShift, child: _TileBusiness()),
                Positioned(left: 43, top: 496.5 + taShift, child: _Connector2()),
                Positioned(left: 89, top: 515 + taShift, child: _Divider2()),
                Positioned(
                  left: 89,
                  top: 460.64 + taShift,
                  child: _LabelBusiness(),
                ),
                Positioned(
                  left: 89,
                  top: 481.68 + taShift,
                  child: _FieldInput(
                    fieldKey: const Key('businessFarm'),
                    width: 299,
                    controller: _business,
                    hint: AppStrings.trOf(context, 'Enter Business name'),
                  ),
                ),
                Positioned(left: 22, top: 533.5 + taShift, child: _TilePhone()),
                Positioned(left: 43, top: 572.5 + taShift, child: _Connector3()),
                Positioned(left: 89, top: 593 + taShift, child: _Divider3()),
                Positioned(left: 89, top: 537.31 + taShift, child: _LabelPhone()),
                Positioned(
                  left: 89,
                  top: 557.69 + taShift,
                  child: _FieldInput(
                    fieldKey: const Key('businessPhone'),
                    width: 200,
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                  ),
                ),
                Positioned(
                  right: 24.5,
                  top: 541 + taShift,
                  child: _VerifiedBadge(),
                ),
                Positioned(left: 22, top: 611.5 + taShift, child: _TileLocation()),
                Positioned(left: 43, top: 650.5 + taShift, child: _Connector4()),
                Positioned(left: 89, top: 670 + taShift, child: _Divider4()),
                Positioned(
                  left: 89,
                  top: 613.54 + taShift,
                  child: _LabelLocation(),
                ),
                Positioned(
                  left: 89,
                  top: 635.12 + taShift,
                  child: _FieldInput(
                    fieldKey: const Key('businessLocation'),
                    width: 240,
                    controller: _location,
                    ellipsis: true,
                    onChanged: (value) {
                      SellerProfileStore.instance.setPickedLocation(
                        label: value,
                      );
                    },
                  ),
                ),
                Positioned(
                  right: 24.5,
                  top: 636.5 + taShift,
                  child: _ChangeLink(onTap: _openLocationMap),
                ),
                Positioned(left: 22, top: 688.5 + taShift, child: _TileAddress()),
                Positioned(left: 89, top: 691.81 + taShift, child: _LabelAddress()),
                Positioned(
                  left: 89,
                  top: 713.28 + taShift,
                  child: _FieldInput(
                    fieldKey: const Key('businessAddress'),
                    width: 299,
                    controller: _address,
                    hint: AppStrings.trOf(context, 'Enter your full address....'),
                  ),
                ),
              ],
            ),
          ),
          ContinueButton(
            buttonKey: const Key('business-continue'),
            enabled: _allFilled,
            loading: _saving,
            onTap: _openVerifyDetails,
          ),
        ],
      ),
    );
  }
}

class _Leaves extends StatelessWidget {
  const _Leaves();

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      Step03BusinessDetailsScreen.leavesAsset,
      width: 212,
      height: 560,
      fit: BoxFit.fill,
    );
  }
}

class _StepLabel extends StatelessWidget {
  const _StepLabel();

  @override
  Widget build(BuildContext context) {
    return Text(AppStrings.trOf(context, 'STEP 03'), style: AppTextStyles.stepLabelMuted);
  }
}

class _ProgressTrack extends StatelessWidget {
  const _ProgressTrack();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: const [
        _Segment(width: 43, color: AppColors.progressActive),
        SizedBox(width: 6),
        _Segment(width: 30, color: AppColors.progressTrack),
        SizedBox(width: 7),
        _Segment(width: 30, color: AppColors.progressTrack),
      ],
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({required this.width, required this.color});

  final double width;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: 5,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(2.5),
      ),
    );
  }
}

class _Subtitle extends StatelessWidget {
  const _Subtitle();

  @override
  Widget build(BuildContext context) {
    return Text(
      AppStrings.trOf(context, "Let's create your profile"),
      style: AppTextStyles.stepSubtitleAlt,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle();

  @override
  Widget build(BuildContext context) {
    return Text(AppStrings.trOf(context, 'Business Details'), style: AppTextStyles.sectionTitle);
  }
}

class _PillNote extends StatelessWidget {
  const _PillNote();

  @override
  Widget build(BuildContext context) {
    final bool isSi = (Localizations.localeOf(context).languageCode == 'si' || Localizations.localeOf(context).languageCode == 'ta');
    return Container(
      constraints: const BoxConstraints(minHeight: 27),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.verifyPillBorder),
        borderRadius: BorderRadius.circular(8),
      ),
      child: isSi
          ? FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                AppStrings.trOf(context, 'All fields are required'),
                style: AppTextStyles.pillNote,
                textAlign: TextAlign.center,
                maxLines: 1,
              ),
            )
          : Text(
              AppStrings.trOf(context, 'All fields are required'),
              style: AppTextStyles.pillNote,
              textAlign: TextAlign.center,
              maxLines: 1,
            ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.color,
    required this.icon,
    required this.iconColor,
  });

  final Color color;
  final IconData icon;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, size: 22, color: iconColor),
    );
  }
}

class _TileName extends StatelessWidget {
  const _TileName();

  @override
  Widget build(BuildContext context) {
    return const _Tile(
      color: AppColors.fieldTileName,
      icon: Icons.person_outline,
      iconColor: AppColors.fieldIconName,
    );
  }
}

class _TileBusiness extends StatelessWidget {
  const _TileBusiness();

  @override
  Widget build(BuildContext context) {
    return const _Tile(
      color: AppColors.fieldTileBusiness,
      icon: Icons.business,
      iconColor: AppColors.fieldIconBusiness,
    );
  }
}

class _TilePhone extends StatelessWidget {
  const _TilePhone();

  @override
  Widget build(BuildContext context) {
    return const _Tile(
      color: AppColors.fieldTilePhone,
      icon: Icons.phone_outlined,
      iconColor: AppColors.fieldIconPhone,
    );
  }
}

class _TileLocation extends StatelessWidget {
  const _TileLocation();

  @override
  Widget build(BuildContext context) {
    return const _Tile(
      color: AppColors.fieldTileLocation,
      icon: Icons.location_on_outlined,
      iconColor: AppColors.fieldIconLocation,
    );
  }
}

class _TileAddress extends StatelessWidget {
  const _TileAddress();

  @override
  Widget build(BuildContext context) {
    return const _Tile(
      color: AppColors.fieldTileAddress,
      icon: Icons.home_outlined,
      iconColor: AppColors.fieldIconAddress,
    );
  }
}

class _Connector extends StatelessWidget {
  const _Connector({required this.height, required this.color});

  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 3,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(1.5),
      ),
    );
  }
}

class _Connector1 extends StatelessWidget {
  const _Connector1();

  @override
  Widget build(BuildContext context) {
    return const _Connector(height: 38, color: AppColors.connectorActive);
  }
}

class _Connector2 extends StatelessWidget {
  const _Connector2();

  @override
  Widget build(BuildContext context) {
    return const _Connector(height: 37, color: AppColors.connectorPending);
  }
}

class _Connector3 extends StatelessWidget {
  const _Connector3();

  @override
  Widget build(BuildContext context) {
    return const _Connector(height: 39, color: AppColors.connectorIdle);
  }
}

class _Connector4 extends StatelessWidget {
  const _Connector4();

  @override
  Widget build(BuildContext context) {
    return const _Connector(height: 38, color: AppColors.connectorIdle);
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return Container(width: 299, height: 1, color: AppColors.fieldDivider);
  }
}

class _Divider1 extends StatelessWidget {
  const _Divider1();

  @override
  Widget build(BuildContext context) => const _Divider();
}

class _Divider2 extends StatelessWidget {
  const _Divider2();

  @override
  Widget build(BuildContext context) => const _Divider();
}

class _Divider3 extends StatelessWidget {
  const _Divider3();

  @override
  Widget build(BuildContext context) => const _Divider();
}

class _Divider4 extends StatelessWidget {
  const _Divider4();

  @override
  Widget build(BuildContext context) => const _Divider();
}

class _LabelName extends StatelessWidget {
  const _LabelName();

  @override
  Widget build(BuildContext context) {
    return Text(AppStrings.trOf(context, 'Your name'), style: AppTextStyles.fieldLabel);
  }
}

/// One editable row: a borderless [TextField] laid out where the design puts
/// the placeholder/value text (box top == design glyph top, zero padding).
class _FieldInput extends StatelessWidget {
  const _FieldInput({
    required this.fieldKey,
    required this.width,
    required this.controller,
    this.hint,
    this.keyboardType,
    this.onChanged,
    this.ellipsis = false,
  });

  final Key fieldKey;
  final double width;
  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;

  /// Ends a long value with "..." while the field is not being edited.
  final bool ellipsis;

  @override
  Widget build(BuildContext context) {
    final Widget field = SizedBox(
      width: width,
      child: TextField(
        key: fieldKey,
        controller: controller,
        keyboardType: keyboardType,
        onChanged: onChanged,
        style: AppTextStyles.fieldValue,
        cursorColor: AppColors.inputCaret,
        cursorWidth: 2,
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: AppTextStyles.fieldPlaceholder,
          isDense: true,
          border: InputBorder.none,
          filled: false,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    );
    if (!ellipsis) return field;
    return _EllipsisWhenIdle(text: controller.text, width: width, child: field);
  }
}

class _EllipsisWhenIdle extends StatefulWidget {
  const _EllipsisWhenIdle({
    required this.text,
    required this.width,
    required this.child,
  });

  final String text;
  final double width;
  final Widget child;

  @override
  State<_EllipsisWhenIdle> createState() => _EllipsisWhenIdleState();
}

class _EllipsisWhenIdleState extends State<_EllipsisWhenIdle> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final bool idle = !_focused && widget.text.isNotEmpty;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (bool focused) => setState(() => _focused = focused),
      child: Stack(
        children: [
          // Stays in the tree (and tappable) so a tap starts editing.
          Opacity(opacity: idle ? 0 : 1, child: widget.child),
          if (idle)
            IgnorePointer(
              child: SizedBox(
                width: widget.width,
                child: Text(
                  widget.text,
                  style: AppTextStyles.fieldValue,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LabelBusiness extends StatelessWidget {
  const _LabelBusiness();

  @override
  Widget build(BuildContext context) {
    return Text(AppStrings.trOf(context, 'Business / Farm Name'), style: AppTextStyles.fieldLabel);
  }
}

class _LabelPhone extends StatelessWidget {
  const _LabelPhone();

  @override
  Widget build(BuildContext context) {
    return Text(AppStrings.trOf(context, 'Phone number'), style: AppTextStyles.fieldLabelMuted);
  }
}

class _LabelLocation extends StatelessWidget {
  const _LabelLocation();

  @override
  Widget build(BuildContext context) {
    return Text(
      AppStrings.trOf(context, 'Business Location'),
      style: AppTextStyles.fieldLabelMuted,
    );
  }
}

class _LabelAddress extends StatelessWidget {
  const _LabelAddress();

  @override
  Widget build(BuildContext context) {
    return Text(AppStrings.trOf(context, 'Business Address'), style: AppTextStyles.fieldLabel);
  }
}

class _VerifiedBadge extends StatelessWidget {
  const _VerifiedBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: AppColors.verifiedBg,
        border: Border.all(color: AppColors.verifiedBorder),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(AppStrings.trOf(context, 'Verified'), style: AppTextStyles.verifiedText),
          const SizedBox(width: 8),
          const Icon(Icons.check_circle, size: 14, color: AppColors.verifiedText),
        ],
      ),
    );
  }
}

class _ChangeLink extends StatelessWidget {
  const _ChangeLink({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Text(
        AppStrings.trOf(context, 'Change'),
        style: AppTextStyles.changeLink,
      ),
    );
  }
}
