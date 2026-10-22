import 'package:flutter/material.dart';

import '../constants/app_constants.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import 'app_badge.dart';
import 'app_icon_badge.dart';
import 'brand_decor.dart';

/// Honest "not built yet" placeholder for a feature area.
///
/// Used wherever a screen/section represents a feature that doesn't exist
/// yet (Safe Circle, Map, Profile tabs; Home's summary cards) so nothing
/// ever implies real/fake data. Swap this out for the real feature UI once
/// that feature is implemented — nothing about the surrounding layout
/// should need to change when that happens.
class AppFeaturePlaceholder extends StatelessWidget {
  const AppFeaturePlaceholder({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.badgeLabel = 'Coming next',
    this.centered = true,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? badgeLabel;

  /// Centered layout suits a full-screen placeholder; set to false for a
  /// left-aligned card embedded in another screen (e.g. Home).
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final crossAxisAlignment = centered
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start;
    final textAlign = centered ? TextAlign.center : TextAlign.start;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: crossAxisAlignment,
      children: [
        _BrandedIcon(icon: icon),
        const SizedBox(height: AppConstants.spacingLg),
        Text(title, style: AppTextStyles.headlineMedium, textAlign: textAlign),
        const SizedBox(height: AppConstants.spacingSm),
        Text(
          message,
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.textSecondary,
          ),
          textAlign: textAlign,
        ),
        if (badgeLabel != null) ...[
          const SizedBox(height: AppConstants.spacingMd),
          AppBadge(label: badgeLabel!),
        ],
      ],
    );
  }
}

/// Icon on a soft brand-tinted disc with a couple of website-style
/// decorative accents (a ring and a yellow dot).
class _BrandedIcon extends StatelessWidget {
  const _BrandedIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 120,
      height: 120,
      child: Stack(
        alignment: Alignment.center,
        children: [
          const BrandOrb(size: 112, color: AppColors.primarySoft),
          const BrandRing(size: 92, color: AppColors.primaryLight),
          AppIconBadge(
            icon: icon,
            size: AppIconBadgeSize.xlarge,
            background: AppColors.surface,
            foreground: AppColors.primary,
          ),
          const Positioned(
            top: 10,
            right: 12,
            child: BrandOrb(size: 12, color: AppColors.accentYellow),
          ),
          const Positioned(
            bottom: 14,
            left: 8,
            child: BrandOrb(size: 8, color: AppColors.accentCoral),
          ),
        ],
      ),
    );
  }
}
