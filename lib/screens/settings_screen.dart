import 'package:flutter/material.dart';

import '../data/product_store.dart';
import '../data/seller_profile_store.dart';
import '../data/session_store.dart';
import '../data/wallet_store.dart';
import '../l10n/app_languages.dart';
import '../l10n/app_strings.dart';
import '../l10n/locale_service.dart';
import '../services/auth_flow.dart';
import '../theme/app_colors.dart';
import '../widgets/hover_press.dart';
import '../widgets/page_header.dart';
import 'about_vpnexues_screen.dart';
import 'app_language_screen.dart';
import 'welcome_seller_screen.dart';

/// Settings screen matching the updated UI layout while preserving all existing
/// language, notification toggle, About, and Logout behaviors.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _handleLogout(BuildContext context) async {
    final NavigatorState navigator = Navigator.of(context);

    ProductStore.instance.clear();
    SellerProfileStore.instance.reset();
    WalletStore.instance.reset();

    SessionStore.instance.endSession();

    await AuthFlow.instance.signOut();

    navigator.pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => const WelcomeSellerScreen(),
      ),
    );
  }

  void _showPolicySheet(
    BuildContext context, {
    required String title,
    required String body,
  }) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  body,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: AppColors.profileMeta,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.homeBg,
      body: Stack(
        children: <Widget>[
          const Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _SettingsBackdropPainter()),
            ),
          ),
          SafeArea(
            bottom: false,
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: <Widget>[
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate(<Widget>[
                      _SettingsHeader(
                        title: AppStrings.trOf(context, 'Settings'),
                      ),
                      const SizedBox(height: 18),
                      const _PreferencesCard(),
                      const SizedBox(height: 14),
                      const _NotificationsCard(),
                      const SizedBox(height: 14),
                      _AppInfoCard(
                        onTermsTap: () => _showPolicySheet(
                          context,
                          title: AppStrings.trOf(
                            context,
                            'Terms & Conditions',
                          ),
                          body: AppStrings.trOf(
                            context,
                            'By selling on VP NEXUES, you agree to list accurate produce details, honor confirmed orders on schedule, and maintain quality standards for buyers.',
                          ),
                        ),
                        onPrivacyTap: () => _showPolicySheet(
                          context,
                          title: AppStrings.trOf(context, 'Privacy Policy'),
                          body: AppStrings.trOf(
                            context,
                            'Your account, KYC documents, and bank payout details are encrypted and used only to verify your seller profile, process orders, and settle earnings.',
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      _LogoutCard(onTap: () => _handleLogout(context)),
                    ]),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsBackdropPainter extends CustomPainter {
  const _SettingsBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = const Color(0xFFEEF5E6)
      ..style = PaintingStyle.fill;

    final Path wave = Path()
      ..moveTo(size.width * 0.42, 0)
      ..quadraticBezierTo(
        size.width * 0.72,
        size.height * 0.16,
        size.width,
        size.height * 0.08,
      )
      ..lineTo(size.width, size.height * 0.78)
      ..quadraticBezierTo(
        size.width * 0.55,
        size.height * 0.88,
        0,
        size.height,
      )
      ..lineTo(0, size.height * 0.74)
      ..quadraticBezierTo(
        size.width * 0.52,
        size.height * 0.52,
        size.width * 0.42,
        0,
      )
      ..close();

    canvas.drawPath(wave, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _SettingsHeader extends StatelessWidget {
  const _SettingsHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Semantics(
          button: true,
          label: 'Back',
          child: GestureDetector(
            key: PageHeader.backKey,
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).maybePop(),
            child: HoverPress.icon(
              child: Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  shape: BoxShape.circle,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Color(0x14000000),
                      blurRadius: 8,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.arrow_back,
                  size: 18,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

class _PreferencesCard extends StatelessWidget {
  const _PreferencesCard();

  @override
  Widget build(BuildContext context) {
    return _SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _SectionTitle(AppStrings.trOf(context, 'Preferences')),
          const SizedBox(height: 12),
          InkWell(
            key: const Key('settings-language'),
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const AppLanguageScreen(),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: ValueListenableBuilder<Locale>(
                valueListenable: LocaleService.instance.locale,
                builder: (BuildContext context, Locale locale, _) {
                  final String languageName =
                      AppLanguages.nativeNames[locale.languageCode] ?? 'English';
                  return Row(
                    children: <Widget>[
                      const _SquareIconBadge(
                        icon: Icons.translate_rounded,
                        backgroundColor: Color(0xFFE7F2DD),
                        iconColor: Color(0xFF286939),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          AppStrings.trOf(context, 'Language'),
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        languageName,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1B5B32),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: Color(0xFF4B524E),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NotificationsCard extends StatefulWidget {
  const _NotificationsCard();

  @override
  State<_NotificationsCard> createState() => _NotificationsCardState();
}

class _NotificationsCardState extends State<_NotificationsCard> {
  final List<bool> _toggleStates = <bool>[true, false];

  void _onToggleChanged(int index) {
    setState(() {
      _toggleStates[index] = !_toggleStates[index];
    });
  }

  @override
  Widget build(BuildContext context) {
    return _SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _SectionTitle(AppStrings.trOf(context, 'Notifications')),
          const SizedBox(height: 12),
          _ToggleMenuRow(
            icon: Icons.view_in_ar_outlined,
            title: AppStrings.trOf(context, 'New Orders'),
            subtitle: AppStrings.trOf(
              context,
              'Alert me the moment an order arrives',
            ),
            value: _toggleStates[0],
            onChanged: () => _onToggleChanged(0),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(
              height: 1,
              thickness: 1,
              color: Color(0xFFEEEEEE),
            ),
          ),
          _ToggleMenuRow(
            icon: Icons.notifications_none_rounded,
            title: AppStrings.trOf(context, 'Stock Alerts'),
            subtitle: AppStrings.trOf(context, 'When a product is running low'),
            value: _toggleStates[1],
            onChanged: () => _onToggleChanged(1),
          ),
        ],
      ),
    );
  }
}

class _AppInfoCard extends StatelessWidget {
  const _AppInfoCard({
    required this.onTermsTap,
    required this.onPrivacyTap,
  });

  final VoidCallback onTermsTap;
  final VoidCallback onPrivacyTap;

  @override
  Widget build(BuildContext context) {
    return _SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _SectionTitle(AppStrings.trOf(context, 'App Info')),
          const SizedBox(height: 12),
          _NavMenuRow(
            rowKey: const Key('settings-about'),
            icon: Icons.info_outline_rounded,
            title: AppStrings.trOf(context, 'About VP NEXUES'),
            subtitle: AppStrings.trOf(context, 'Version 1.0'),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const AboutVpnexuesScreen(),
                ),
              );
            },
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 11),
            child: Divider(
              height: 1,
              thickness: 1,
              color: Color(0xFFEEEEEE),
            ),
          ),
          _NavMenuRow(
            icon: Icons.description_outlined,
            title: AppStrings.trOf(context, 'Terms & Conditions'),
            onTap: onTermsTap,
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 11),
            child: Divider(
              height: 1,
              thickness: 1,
              color: Color(0xFFEEEEEE),
            ),
          ),
          _NavMenuRow(
            icon: Icons.verified_user_outlined,
            title: AppStrings.trOf(context, 'Privacy Policy'),
            onTap: onPrivacyTap,
          ),
        ],
      ),
    );
  }
}

class _LogoutCard extends StatelessWidget {
  const _LogoutCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFFDF2F1),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFF3D9D7)),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x0A000000),
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: <Widget>[
              const _SquareIconBadge(
                icon: Icons.logout_rounded,
                backgroundColor: Color(0xFFFCE2E0),
                iconColor: Color(0xFFC94436),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      AppStrings.trOf(context, 'Log Out'),
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFC94436),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      AppStrings.trOf(context, 'Sign out from your account'),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w400,
                        color: Color(0xFF6E6260),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: Color(0xFF4B524E),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.profileCardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x0D000000)),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x0F000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 15.5,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: AppColors.textPrimary,
      ),
    );
  }
}

class _SquareIconBadge extends StatelessWidget {
  const _SquareIconBadge({
    required this.icon,
    required this.backgroundColor,
    required this.iconColor,
  });

  final IconData icon;
  final Color backgroundColor;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(icon, size: 19, color: iconColor),
    );
  }
}

class _CircleIconBadge extends StatelessWidget {
  const _CircleIconBadge({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Color(0xFFE7F2DD),
        shape: BoxShape.circle,
      ),
      child: Icon(
        icon,
        size: 19,
        color: const Color(0xFF286939),
      ),
    );
  }
}

class _ToggleMenuRow extends StatelessWidget {
  const _ToggleMenuRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        _SquareIconBadge(
          icon: icon,
          backgroundColor: const Color(0xFFE7F2DD),
          iconColor: const Color(0xFF286939),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w400,
                  color: Color(0xFF6B726D),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onChanged,
          child: HoverPress.control(
            child: _Toggle(on: value),
          ),
        ),
      ],
    );
  }
}

class _NavMenuRow extends StatelessWidget {
  const _NavMenuRow({
    this.rowKey,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  });

  final Key? rowKey;
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: rowKey,
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: <Widget>[
            _CircleIconBadge(icon: icon),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (subtitle != null) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w400,
                        color: Color(0xFF6B726D),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: Color(0xFF4B524E),
            ),
          ],
        ),
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      width: 46,
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 2.5),
      alignment: on ? Alignment.centerRight : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: on ? const Color(0xFF2E7D47) : const Color(0xFFDCE1DD),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Container(
        width: 21,
        height: 21,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Color(0x22000000),
              blurRadius: 3,
              offset: Offset(0, 1),
            ),
          ],
        ),
      ),
    );
  }
}
