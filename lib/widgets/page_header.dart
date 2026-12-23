import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'hover_press.dart';

/// Shared top-bar used by every page: back circle + title.
/// Matches the Wallet header sizing (35px circle, 18px bold title).
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.onBack,
    this.backButtonKey,
    this.titleKey,
  });

  static const ValueKey<String> backKey = ValueKey<String>('page-header-back');

  final String title;
  final VoidCallback? onBack;
  final Key? backButtonKey;
  final Key? titleKey;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 412,
      height: 35,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned(
            left: 26,
            top: 0,
            child: BackCircleButton(
              key: backButtonKey ?? backKey,
              onTap: onBack ?? () => Navigator.of(context).maybePop(),
            ),
          ),
          Positioned(
            left: 80,
            top: 7,
            width: 260,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                title,
                key: titleKey,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Standard back arrow button used across the app.
///
/// 35x35 white circle with back arrow icon (matches Wallet header).
class BackCircleButton extends StatelessWidget {
  const BackCircleButton({
    super.key,
    this.onTap,
    this.iconColor = AppColors.textPrimary,
  });

  final VoidCallback? onTap;
  final Color iconColor;

  static const double size = 35;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Back',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap ?? () => Navigator.of(context).maybePop(),
        child: HoverPress.icon(
          child: Container(
            width: size,
            height: size,
            decoration: const BoxDecoration(
              color: AppColors.surface,
              shape: BoxShape.circle,
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 2,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Icon(Icons.arrow_back, size: 19, color: iconColor),
          ),
        ),
      ),
    );
  }
}
