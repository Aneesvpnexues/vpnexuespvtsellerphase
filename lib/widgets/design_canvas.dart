import 'package:flutter/material.dart';

import 'artboard.dart';
import 'focus_reveal_host.dart';

/// Scales a fixed-size Zeplin artboard to the available width and trims the
/// artboard's own status-bar strip so the design padding below it stays as the
/// gap at the top of the screen. The real platform status bar is handled by
/// [SafeArea], which is why the artboard's own status-bar strip is dropped here.
///
/// Hosts a [FocusRevealHost] so a focused text field scrolls above the soft
/// keyboard when the Scaffold shrinks the viewport.
class DesignCanvas extends StatelessWidget {
  const DesignCanvas({
    super.key,
    required this.designWidth,
    required this.designHeight,
    required this.trimTop,
    required this.child,
    this.fitContentHeight,
  });

  /// Design height that must be visible without scrolling. Short screens
  /// scale down to fit it; the keyboard does not change the scale.
  final double? fitContentHeight;

  final double designWidth;
  final double designHeight;
  final double trimTop;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return FocusRevealHost(
      child: LayoutBuilder(
        builder: (context, constraints) {
        double scale = (constraints.maxWidth / designWidth).clamp(
          0.4,
          Artboard.defaultMaxScale,
        );
        final double? fit = fitContentHeight;
        if (fit != null) {
          final view = View.of(context);
          final double fullHeight = constraints.maxHeight +
              view.viewInsets.bottom / view.devicePixelRatio;
          final double heightScale = fullHeight / fit;
          if (heightScale < scale) scale = heightScale;
        }
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Center(
            child: SizedBox(
              width: designWidth * scale,
              height: (designHeight - trimTop) * scale,
              child: FittedBox(
                fit: BoxFit.contain,
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: designWidth,
                  height: designHeight - trimTop,
                  child: Stack(
                    clipBehavior: Clip.hardEdge,
                    children: [
                      Positioned(
                        left: 0,
                        top: -trimTop,
                        width: designWidth,
                        height: designHeight,
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1,
                          child: child,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
}
