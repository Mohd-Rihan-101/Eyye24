import 'package:flutter/material.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/brand_decor.dart';

/// Home's Emergency SOS action.
///
/// A compact, high-visibility deep-red card (white text, soft red glow) —
/// deliberately not a full-width slab, so Home doesn't read as an
/// emergency screen. Red is reserved for SOS via [AppColors.sosGradient].
///
/// [onPressed] preserves the exact existing SOS behavior (an honest "not
/// connected yet" notice) — this widget only owns presentation. No real
/// alert is sent from here.
class HomeSosCard extends StatelessWidget {
  const HomeSosCard({
    super.key,
    required this.onPressed,
    this.statusLabel = 'Not connected yet',
  });

  final VoidCallback onPressed;

  /// The honest one-line state under the title — "Not connected yet", or
  /// that tapping opens a demo that sends nothing.
  final String statusLabel;

  static const double _radius = AppConstants.radiusCard;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Send Emergency Alert. $statusLabel.',
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: AppColors.sosGradient,
          borderRadius: BorderRadius.circular(_radius),
          boxShadow: [
            BoxShadow(
              color: AppColors.sosEmergency.withValues(alpha: 0.32),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(_radius),
          child: InkWell(
            onTap: onPressed,
            child: Stack(
              children: [
                Positioned(
                  top: -34,
                  right: -30,
                  child: BrandRing(
                    size: 118,
                    color: Colors.white.withValues(alpha: 0.10),
                    strokeWidth: 14,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.sos_rounded,
                          color: AppColors.sosEmergency,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'EMERGENCY SOS',
                              style: AppTextStyles.labelSmall.copyWith(
                                letterSpacing: 1.2,
                                color: Colors.white.withValues(alpha: 0.85),
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Send Emergency Alert',
                              style: TextStyle(
                                fontFamily: AppTextStyles.fontFamily,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              statusLabel,
                              style: AppTextStyles.bodySmall.copyWith(
                                fontSize: 12,
                                color: Colors.white.withValues(alpha: 0.85),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.arrow_forward_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
