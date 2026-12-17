import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import 'hover_press.dart';

/// Shared top-bar used by every page: a 26px white back circle and a 20px
/// Inter title. The caller places this widget at the page's screen-level
/// header origin; inside DesignCanvas screens that means `top: 24 + trimTop`.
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
      height: 26,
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
            left: 68,
            top: 4,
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
                style: AppTextStyles.pageHeader,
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
/// Fixed 26x26 white circle with a back arrow icon so every screen's
/// back button looks and measures the same.
class BackCircleButton extends StatelessWidget {
  const BackCircleButton({
    super.key,
    this.onTap,
    this.iconColor = AppColors.textPrimary,
  });

  final VoidCallback? onTap;
  final Color iconColor;

  static const double size = 26;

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
                  color: Color(0x14000000),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Icon(Icons.arrow_back, size: 14, color: iconColor),
          ),
        ),
      ),
    );
  }
}
