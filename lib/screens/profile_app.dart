import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../theme/app_colors.dart';
import 'help_support_screen.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';

/// Entry point for the App tab of the profile (Zeplin
/// "Android Compact - 153"). The tabbar and sliding section live in
/// [ProfileScreen], so this screen simply opens that page on tab 2.
class ProfileAppScreen extends StatelessWidget {
  const ProfileAppScreen({super.key});

  @override
  Widget build(BuildContext context) => const ProfileScreen(initialTab: 2);
}

/// App-tab list card (Zeplin 153): white card x24..388, icon tiles 34x34 at
/// card-rel x22. Holds Settings and Help & Support split by a divider; Log
/// out lives in the Settings page instead.
class ProfileAppListCard extends StatelessWidget {
  const ProfileAppListCard({super.key});

  static const _title = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 1.0,
    color: AppColors.textPrimary,
  );
  static const _subtitle = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w400,
    height: 1.0,
    color: AppColors.listSubtitle,
  );
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 375,
      height: 156,
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Settings (design: cap top y641, subtitle cap top y657) — opens
          // the SettingsScreen (profile 162-equivalent, anees settings page).
          Positioned(
            left: 16,
            top: 14,
            width: 332,
            height: 63,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 6,
                    top: 6,
                    child: _AppIconTile(
                      icon: Icons.settings_outlined,
                      tileColor: AppColors.listIconTile,
                      ink: AppColors.appIconInk,
                    ),
                  ),
                  Positioned(
                    left: 52,
                    top: 9,
                    child: Text(
                      AppStrings.trOf(context, 'Settings'),
                      style: _title,
                    ),
                  ),
                  Positioned(
                    left: 52,
                    top: 26,
                    child: Text(
                      AppStrings.trOf(context, 'Language, notifications'),
                      style: _subtitle,
                    ),
                  ),
                  Positioned(left: 325, top: 25, child: _AppChevron()),
                ],
              ),
            ),
          ),
          const Positioned(left: 16, right: 16, top: 78, child: _Divider()),

          // Help & Support (design: cap top y706.5, title only).
          Positioned(
            left: 16,
            top: 80,
            width: 332,
            height: 63,
            child: GestureDetector(
              key: const Key('profile-help'),
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const HelpSupportScreen(),
                ),
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 6,
                    top: 12,
                    child: _AppIconTile(
                      icon: Icons.help_outline,
                      tileColor: AppColors.listIconTile,
                      ink: AppColors.appIconInk,
                    ),
                  ),
                  Positioned(
                    left: 52,
                    top: 23,
                    child: Text(
                      AppStrings.trOf(context, 'Help & Support'),
                      style: _title,
                    ),
                  ),
                  Positioned(left: 325, top: 25, child: _AppChevron()),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AppIconTile extends StatelessWidget {
  const _AppIconTile({
    required this.icon,
    required this.tileColor,
    required this.ink,
  });

  final IconData icon;
  final Color tileColor;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: tileColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 20, color: ink),
    );
  }
}

class _AppChevron extends StatelessWidget {
  const _AppChevron();

  @override
  Widget build(BuildContext context) {
    return const Icon(
      Icons.chevron_right,
      size: 22,
      color: AppColors.chevronGray,
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 1,
      child: ColoredBox(color: AppColors.listDivider),
    );
  }
}
