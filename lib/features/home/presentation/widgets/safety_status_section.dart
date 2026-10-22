import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';

/// Home's "Your Safety Status" module.
///
/// Reflects the real local Location Consent choice (see
/// [LocationConsentController]) rather than inventing a live "Safe" state —
/// there is no real GPS/permission/backend connection yet, so this only
/// ever describes local setup progress, never a fabricated live status.
///
/// Green = setup complete, warm amber = setup still needed.
class SafetyStatusSection extends StatelessWidget {
  const SafetyStatusSection({
    super.key,
    required this.setupComplete,
    required this.onContinueSetup,
  });

  final bool setupComplete;
  final VoidCallback onContinueSetup;

  @override
  Widget build(BuildContext context) {
    final foreground = setupComplete ? AppColors.success : AppColors.warning;
    return AppCard(
      tone: setupComplete ? AppCardTone.success : AppCardTone.warning,
      onTap: setupComplete ? null : onContinueSetup,
      child: Row(
        children: [
          AppIconBadge(
            icon: setupComplete ? Icons.shield_rounded : Icons.shield_outlined,
            background: AppColors.surface,
            foreground: foreground,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  setupComplete
                      ? 'Safety Setup Complete'
                      : 'Complete Your Safety Setup',
                  style: AppTextStyles.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  setupComplete
                      ? 'Your location sharing preferences are set.'
                      : 'Finish location setup so your Safe Circle '
                            'can stay connected.',
                  style: AppTextStyles.bodySmall.copyWith(fontSize: 12.5),
                ),
              ],
            ),
          ),
          if (!setupComplete) ...[
            const SizedBox(width: 6),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textPrimary,
            ),
          ],
        ],
      ),
    );
  }
}
