import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../data/api_error.dart';
import '../data/seller_profile_store.dart';
import '../data/supabase_product_api.dart';
import '../l10n/app_strings.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/design_canvas.dart';
import '../widgets/hover_press.dart';
import '../widgets/page_header.dart';
import '../widgets/label_text.dart';
import '../widgets/seller_avatar.dart';
import '../widgets/app_notice.dart';
// import 'bank_detaile.dart';
// import 'business_details_screen.dart';
// import 'seller_home_screen.dart';
// import 'verify_detaile.dart';

/// Personal Details - editable replica of Zeplin "Android Compact - 159"
/// (project 6a8d49709e27bd8b35213d35,
/// screen 6ad1af843d0244e28bb51c66).
///
/// Built against a 412x917 artboard. Same zoom-scroll pattern as 117/123/132/135:
/// fit width, scroll vertically.
class PersonalDetailsScreen extends StatefulWidget {
  const PersonalDetailsScreen({super.key, this.profileSaver});

  /// Persists the profile. Defaults to [SupabaseProductApi.saveSellerProfile].
  final SellerProfileSaver? profileSaver;

  /// Fallback for tests that cannot inject [profileSaver].
  @visibleForTesting
  static SellerProfileSaver? debugProfileSaver;

  static const double designWidth = 412;
  static const double designHeight = 917;
  static const double trimTop = 49;

  @override
  State<PersonalDetailsScreen> createState() => _PersonalDetailsScreenState();
}

class _PersonalDetailsScreenState extends State<PersonalDetailsScreen> {
  late final TextEditingController _name;
  late final TextEditingController _mobile;
  late final TextEditingController _email;
  late SellerType _sellerType;
  String? _avatarUrl;
  bool _isUploading = false;
  bool _saving = false;

 @override
void initState() {
  super.initState();

  final SellerProfileStore store = SellerProfileStore.instance;

  _name = TextEditingController(text: store.name);
  _mobile = TextEditingController(text: store.mobile);
  _email = TextEditingController(text: store.email);

  _sellerType = store.sellerType;

  // Load previously saved image
  _avatarUrl = store.avatarUrl;
}

  @override
  void dispose() {
    _name.dispose();
    _mobile.dispose();
    _email.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    AppNotice.show(context, message);
  }

  /// TEMPORARILY local-only avatar save: the Cloudinary + Supabase upload
  /// pipeline is being reworked, so the picked image is encoded straight into
  /// a local `data:` URI and persisted through the seller profile store
  /// instead of being pushed to the remote storage.
  Future<void> _pickAndUploadAvatar() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
      maxWidth: 1024,
      maxHeight: 1024,
    );
    if (picked == null) return;

    setState(() => _isUploading = true);

    try {
      final bytes = await picked.readAsBytes();
      final avatarUrl = _localAvatarDataUri(bytes, picked.name);
      setState(() => _avatarUrl = avatarUrl);

      SellerProfileStore.instance.save(
        name: _name.text.trim(),
        mobile: _mobile.text.trim(),
        email: _email.text.trim(),
        sellerType: _sellerType,
        avatarUrl: avatarUrl,
      );
    } catch (e) {
      if (mounted) _showMessage(AppStrings.trOf(context, 'Failed to save avatar. Please try again.'));
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  /// Encodes the picked avatar bytes as a local `data:<mime>;base64` URI so
  /// the photo is saved on-device and renders everywhere the avatar shows up
  /// (Personal Details, Profile) while the remote upload is disabled.
  String _localAvatarDataUri(List<int> bytes, String filename) {
    final String mimeType = filename.toLowerCase().endsWith('.png')
        ? 'image/png'
        : 'image/jpeg';
    return 'data:$mimeType;base64,${base64Encode(bytes)}';
  }

  Future<void> _save() async {
    if (_saving) return;
    final String name = _name.text.trim();
    final String mobile = _mobile.text.trim();
    final String email = _email.text.trim();

    if (name.isEmpty) {
      _showMessage(AppStrings.trOf(context, 'Enter your full name.'));
      return;
    }
    final int mobileDigits = mobile.replaceAll(RegExp(r'\D'), '').length;
    if (mobileDigits < 10 || mobileDigits > 13) {
      _showMessage(AppStrings.trOf(context, 'Enter a valid mobile number.'));
      return;
    }
    if (email.isNotEmpty &&
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      _showMessage(AppStrings.trOf(context, 'Enter a valid email address.'));
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final SellerProfileSaver save = widget.profileSaver ??
        PersonalDetailsScreen.debugProfileSaver ??
        _saveToSupabase;
    try {
      await save(
        name: name,
        mobile: mobile,
        sellerType: _sellerType.dbValue,
        businessName: name,
        businessLocation: '',
        businessAddress: '',
      );
      // TEMPORARILY the avatar is saved locally only (see
      // [_pickAndUploadAvatar]) — the Supabase avatar write is disabled while
      // the remote upload pipeline is being reworked.
    } on ApiException catch (error) {
      // The save did not happen — keep the seller here with the real
      // message instead of pretending it succeeded.
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage(error.message);
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage(AppStrings.trOf(context, 'Could not save profile. Please try again.'));
      return;
    }
    SellerProfileStore.instance.save(
      name: name,
      mobile: mobile,
      email: email,
      sellerType: _sellerType,
      avatarUrl: _avatarUrl,
    );
    if (!mounted) return;
    _showMessage(AppStrings.trOf(context, 'Personal details saved.'));

    // Return to Profile page after saving (guard against duplicate pops).
    final ModalRoute<dynamic>? route = ModalRoute.of(context);
    if (route != null && route.isCurrent && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  static Future<String> _saveToSupabase({
    required String name,
    required String mobile,
    required String sellerType,
    required String businessName,
    required String businessLocation,
    required String businessAddress,
    String? avatarUrl,
  }) {
    return SupabaseProductApi().saveSellerProfile(
      name: name,
      mobile: mobile,
      sellerType: sellerType,
      businessName: businessName,
      businessLocation: businessLocation,
      businessAddress: businessAddress,
      avatarUrl: avatarUrl,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.homeBg,
      body: SafeArea(
        bottom: false,
        child: DesignCanvas(
          designWidth: PersonalDetailsScreen.designWidth,
          designHeight: PersonalDetailsScreen.designHeight,
          trimTop: PersonalDetailsScreen.trimTop,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                top: 73,
                child: PageHeader(
                  title: AppStrings.trOf(context, 'Personal Details'),
                  backButtonKey: ValueKey<String>('personal-details-back'),
                ),
              ),
              Positioned(
                left: 153,
                top: 148,
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _name,
                  builder: (context, value, _) =>
                      _Avatar(
                        initials: initialsForName(value.text),
                        avatarUrl: _avatarUrl,
                        isUploading: _isUploading,
                        onCameraTap: _pickAndUploadAvatar,
                      ),
                ),
              ),
              Positioned(
                left: 25,
                top: 287,
                child: _FormCard(
                  name: _name,
                  mobile: _mobile,
                  email: _email,
                  sellerType: _sellerType,
                  onSellerTypeSelected: (type) =>
                      setState(() => _sellerType = type),
                ),
              ),
              Positioned(
  left: 25,
  top: 287 + 22 + 25 + 1 + 41 + 9 + 25 + 1 + 41 + 9 + 25 + 1 + 41 + 9 + 25 + 1 + 31 + 22 + 22,
  child: _SaveBar(saving: _saving, onTap: _save),
),
            ],
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.initials,
    this.avatarUrl,
    this.isUploading = false,
    this.onCameraTap,
  });

  final String initials;
  final String? avatarUrl;
  final bool isUploading;
  final VoidCallback? onCameraTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 105,
      height: 105,
      child: Stack(
        children: [
          SellerAvatar(
            initials: initials,
            avatarUrl: avatarUrl,
            size: 105,
          ),
        Positioned(
          left: 71,
          top: 70,
          child: GestureDetector(
            onTap: isUploading ? null : onCameraTap,
            child: Container(
              width: 33,
              height: 33,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.personalCameraBorder),
              ),
              child: Stack(
                children: [
                  const Image(
                    image: AssetImage('assets/personal/ic_camera.png'),
                    width: 17,
                    height: 17,
                  ),
                  if (isUploading)
                    Container(
                      width: 33,
                      height: 33,
                      alignment: Alignment.center,
                      child: const CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation(
                          AppColors.personalAvatarEnd,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
      ),
    );
  }
}

class _FormCard extends StatelessWidget {
  const _FormCard({
    required this.name,
    required this.mobile,
    required this.email,
    required this.sellerType,
    required this.onSellerTypeSelected,
  });

  final TextEditingController name;
  final TextEditingController mobile;
  final TextEditingController email;
  final SellerType sellerType;
  final ValueChanged<SellerType> onSellerTypeSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 362,
      decoration: BoxDecoration(
        color: AppColors.profileCardBg,
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        border: Border.all(color: Color(0x14000000)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(21, 17, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _FormField(
              label: AppStrings.trOf(context, 'Full Name'),
              child: _InputSurface(
                icon: const Image(
                  image: AssetImage('assets/personal/ic_user.png'),
                  width: 16,
                  height: 16,
                ),
                field: _PersonalTextField(
                  fieldKey: const ValueKey('personal-name-field'),
                  controller: name,
                  hintText: AppStrings.trOf(context, 'Your full name'),
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  maxLength: 40,
                ),
              ),
            ),
            const SizedBox(height: 9),
            _FormField(
              label: AppStrings.trOf(context, 'Mobile Number'),
              child: _InputSurface(
                icon: const Image(
                  image: AssetImage('assets/personal/ic_phone.png'),
                  width: 14,
                  height: 18,
                ),
                field: _PersonalTextField(
                  fieldKey: const ValueKey('personal-mobile-field'),
                  controller: mobile,
                  hintText: AppStrings.trOf(context, 'Enter mobile number'),
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  maxLength: 16,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9+\-\s]')),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 9),
            _FormField(
              label: AppStrings.trOf(context, 'Email'),
              optionalLabel: AppStrings.trOf(context, '(optional)'),
              child: _InputSurface(
                icon: const Image(
                  image: AssetImage('assets/personal/ic_mail.png'),
                  width: 16,
                  height: 16,
                ),
                field: _PersonalTextField(
                  fieldKey: const ValueKey('personal-email-field'),
                  controller: email,
                  hintText: AppStrings.trOf(context, 'you@example.com'),
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.done,
                  maxLength: 80,
                ),
              ),
            ),
            const SizedBox(height: 9),
            
_FormField(
  label: AppStrings.trOf(context, 'Seller Type'),
  child: (Localizations.localeOf(context).languageCode == 'ml')
      ? Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            _SellerTypePill(
              pillKey: const ValueKey('seller-type-farmer'),
              width: null,
              label: AppStrings.trOf(context, 'Farmer'),
              selected: sellerType == SellerType.farmer,
              onTap: () => onSellerTypeSelected(SellerType.farmer),
            ),
            _SellerTypePill(
              pillKey: const ValueKey('seller-type-trader'),
              width: null,
              label: AppStrings.trOf(context, 'Trader'),
              selected: sellerType == SellerType.trader,
              onTap: () => onSellerTypeSelected(SellerType.trader),
            ),
            _SellerTypePill(
              pillKey: const ValueKey('seller-type-fpo'),
              width: null,
              label: AppStrings.trOf(context, 'FPO / Group'),
              selected: sellerType == SellerType.fpo,
              onTap: () => onSellerTypeSelected(SellerType.fpo),
            ),
          ],
        )
      : Row(
          children: [
            _SellerTypePill(
              pillKey: const ValueKey('seller-type-farmer'),
              width: 77,
              label: AppStrings.trOf(context, 'Farmer'),
              selected: sellerType == SellerType.farmer,
              onTap: () => onSellerTypeSelected(SellerType.farmer),
            ),
            const SizedBox(width: 20),
            _SellerTypePill(
              pillKey: const ValueKey('seller-type-trader'),
              width: 89,
              label: AppStrings.trOf(context, 'Trader'),
              selected: sellerType == SellerType.trader,
              onTap: () => onSellerTypeSelected(SellerType.trader),
            ),
            const SizedBox(width: 19),
            _SellerTypePill(
              pillKey: const ValueKey('seller-type-fpo'),
              width: 111,
              label: AppStrings.trOf(context, 'FPO / Group'),
              selected: sellerType == SellerType.fpo,
              onTap: () => onSellerTypeSelected(SellerType.fpo),
            ),
          ],
        ),
),

          ],
        ),
      ),
    );
  }
}

/// One label/control block of the personal-details form: a 25 px label row
/// (with an optional trailing hint such as "(optional)"), a 1 px gap, then
/// the control. Shared by every field so label alignment, label→control gap
/// and the 9 px gap between blocks (applied by the parent column) are
/// identical for all rows instead of being re-typed per field.
class _FormField extends StatelessWidget {
  const _FormField({
    required this.label,
    required this.child,
    this.optionalLabel,
  });

  final String label;
  final String? optionalLabel;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 25,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              LabelText(label, AppTextStyles.personalLabel),
              if (optionalLabel != null) ...[
                const SizedBox(width: 6),
                LabelText(optionalLabel!, AppTextStyles.personalOptional),
              ],
            ],
          ),
        ),
        const SizedBox(height: 1),
        child,
      ],
    );
  }
}

class _PersonalTextField extends StatelessWidget {
  const _PersonalTextField({
    required this.fieldKey,
    required this.controller,
    required this.hintText,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.none,
    this.textInputAction,
    required this.maxLength,
    this.inputFormatters = const <TextInputFormatter>[],
  });

  final Key fieldKey;
  final TextEditingController controller;
  final String hintText;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;
  final TextInputAction? textInputAction;
  final int maxLength;
  final List<TextInputFormatter> inputFormatters;

  @override
  Widget build(BuildContext context) {
    final TextStyle textStyle = AppTextStyles.personalValue.copyWith(
      height: 25 / 12,
      leadingDistribution: TextLeadingDistribution.even,
    );
    return SizedBox(
      width: 255,
      height: 25,
      child: TextField(
        key: fieldKey,
        controller: controller,
        keyboardType: keyboardType,
        textCapitalization: textCapitalization,
        textInputAction: textInputAction,
        maxLines: 1,
        style: textStyle,
        cursorColor: AppColors.inputCaret,
        inputFormatters: [
          LengthLimitingTextInputFormatter(maxLength),
          ...inputFormatters,
        ],
        decoration: InputDecoration.collapsed(
          hintText: hintText,
          hintStyle: AppTextStyles.personalPlaceholder.copyWith(
            height: 25 / 12,
            leadingDistribution: TextLeadingDistribution.even,
          ),
        ),
      ),
    );
  }
}

/// The 319x41 field background with its leading icon and text field laid
/// out in one row so icon and text share a single vertical center instead
/// of being positioned separately against the box.
class _InputSurface extends StatelessWidget {
  const _InputSurface({required this.icon, required this.field});

  final Widget icon;
  final Widget field;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 319,
      height: 41,
      decoration: const BoxDecoration(
        color: AppColors.orderPale,
        borderRadius: BorderRadius.all(Radius.circular(10)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const SizedBox(width: 10),
          // Fixed 16 px slot so every icon starts at the same x and the
          // text always begins at the same x, whatever the icon width.
          SizedBox(
            width: 16,
            child: Align(alignment: Alignment.centerLeft, child: icon),
          ),
          const SizedBox(width: 20),
          field,
        ],
      ),
    );
  }
}

class _SellerTypePill extends StatelessWidget {
  const _SellerTypePill({
    required this.pillKey,
    required this.width,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Key pillKey;
  final double? width;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool isMl = Localizations.localeOf(context).languageCode == 'ml';
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        key: pillKey,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: HoverPress.chip(
          child: Container(
            width: width,
            constraints: BoxConstraints(minHeight: 31),
            padding: isMl ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6) : EdgeInsets.zero,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? AppColors.orderDark : AppColors.homeBg,
              borderRadius: const BorderRadius.all(Radius.circular(14)),
              border: selected
                  ? null
                  : Border.all(color: const Color(0x12000000)),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: isMl ? 2 : 1,
              softWrap: isMl,
              overflow: TextOverflow.ellipsis,
              style: selected
                  ? AppTextStyles.personalPillActive
                  : AppTextStyles.personalPillIdle,
            ),
          ),
        ),
      ),
    );
  }
}

class _SaveBar extends StatelessWidget {
  const _SaveBar({required this.onTap, this.saving = false});

  final VoidCallback onTap;
  final bool saving;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: AppStrings.trOf(context, 'Save changes'),
      child: GestureDetector(
        key: const ValueKey('save-personal-details'),
        behavior: HitTestBehavior.opaque,
        onTap: saving ? null : onTap,
        child: HoverPress.button(
          child: Container(
            width: 362,
            height: 53,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.orderDark,
              borderRadius: BorderRadius.all(Radius.circular(26)),
            ),
            child: saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.limeAccent,
                    ),
                  )
                : Text(
                    AppStrings.trOf(context, 'Save changes'),
                    style: AppTextStyles.personalSave,
                  ),
          ),
        ),
      ),
    );
  }
}
