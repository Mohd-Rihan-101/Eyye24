import 'package:flutter/material.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/brand_decor.dart';

/// Home's branded hero — the eyye24.com hero translated to mobile.
///
/// The website pairs a soft light shape with a large magenta→coral gradient
/// circle and strong black headline type; this does the same: a faint
/// blush surface, a big cropped gradient orb (with a white shield) and
/// concentric rings in the top-right corner, and dark heading text below.
/// Not a full-bleed pink block — brand color is an accent on a light card.
///
/// Decoration is confined to a reserved top band so the headline never sits
/// on the gradient (dark text on coral would be low-contrast) at any width.
/// All shapes are plain widgets — no image asset.
class HomeHeroBanner extends StatelessWidget {
  const HomeHeroBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 12 * (1 - t)), child: child),
      ),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppConstants.radiusHero),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.primarySoft, AppColors.surface],
          ),
          border: Border.all(color: AppColors.primaryLight),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppConstants.radiusHero),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Decorative cluster (top-right), cropped by the card edge.
              const Positioned(
                top: -74,
                right: -70,
                child: BrandRing(
                  size: 210,
                  color: AppColors.primaryLight,
                  strokeWidth: 2,
                ),
              ),
              const Positioned(
                top: -50,
                right: -44,
                child: BrandOrb(size: 150),
              ),
              const Positioned(
                top: 12,
                right: 17,
                child: Icon(
                  Icons.shield_rounded,
                  size: 40,
                  color: Colors.white,
                ),
              ),
              const Positioned(
                top: 62,
                right: 116,
                child: BrandOrb(size: 14, color: AppColors.accentYellow),
              ),
              const Positioned(
                top: 92,
                right: 96,
                child: BrandOrb(size: 8, color: AppColors.accentCoral),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _Eyebrow(),
                    const SizedBox(height: 56),
                    const Text(
                      'Your family,\nsafer together.',
                      style: AppTextStyles.hero,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Stay connected and protected with EYYE24.',
                      style: AppTextStyles.bodyLarge.copyWith(
                        fontSize: 15,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppConstants.radiusPill),
        border: Border.all(color: AppColors.primaryLight),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.verified_user_rounded,
            size: 14,
            color: AppColors.primary,
          ),
          const SizedBox(width: 6),
          Text(
            'FAMILY SAFETY',
            style: AppTextStyles.labelSmall.copyWith(
              letterSpacing: 1.1,
              color: AppColors.primaryDark,
            ),
          ),
        ],
      ),
    );
  }
}
