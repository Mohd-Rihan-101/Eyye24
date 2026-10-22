import 'package:flutter/material.dart';

import '../constants/app_constants.dart';
import '../theme/app_colors.dart';

/// Surface treatment for [AppCard].
///
/// Cards are not all the same color on purpose (mirrors the website's
/// feature sections): plain white for normal content, tinted surfaces for
/// highlights, and navy for high-contrast information.
enum AppCardTone {
  /// White with a subtle border — ordinary content.
  surface(AppColors.surface, AppColors.border),

  /// Website cream — warm feature highlights.
  cream(AppColors.cream, Color(0xFFFBE9B5)),

  /// Faint brand tint — soft brand highlights.
  blush(AppColors.primarySoft, Color(0xFFFFD3DB)),

  /// Positive/safe state.
  success(AppColors.successSoft, Color(0xFFBFE3CB)),

  /// Attention state.
  warning(AppColors.warningSoft, Color(0xFFF4D79B)),

  /// Deep navy — important, high-contrast content (use light text on it).
  navy(AppColors.navy, AppColors.navy);

  const AppCardTone(this.background, this.borderColor);
  final Color background;
  final Color borderColor;
}

/// Rounded container following the app's card styling: generous radius,
/// hairline border, no heavy shadow.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppConstants.spacingMd),
    this.tone = AppCardTone.surface,
    this.radius = AppConstants.radiusCard,
    this.onTap,
    this.clipBehavior = Clip.antiAlias,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final AppCardTone tone;
  final double radius;

  /// When non-null the whole card is tappable with an ink response.
  final VoidCallback? onTap;

  /// Use [Clip.none] if [child] intentionally paints outside the card.
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: tone.borderColor),
    );
    return Material(
      color: tone.background,
      shape: shape,
      clipBehavior: clipBehavior,
      child: InkWell(
        onTap: onTap,
        customBorder: shape,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
