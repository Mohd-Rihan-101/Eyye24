import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/demo_badge.dart';

/// Home Quick Actions entry into Screen Time.
class ScreenTimeEntryCard extends StatelessWidget {
  const ScreenTimeEntryCard({
    super.key,
    required this.onTap,
    this.isDemo = true,
  });

  final VoidCallback onTap;

  /// Shows the DEMO badge (the screen shows sample data).
  final bool isDemo;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Screen Time',
    child: AppCard(
      radius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      onTap: onTap,
      child: Row(
        children: [
          const AppIconBadge(
            icon: Icons.hourglass_bottom_rounded,
            size: AppIconBadgeSize.small,
            background: AppColors.cream,
            foreground: AppColors.warning,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Screen Time',
                  style: AppTextStyles.titleMedium.copyWith(fontSize: 14.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  'Daily usage & limits',
                  style: AppTextStyles.bodySmall.copyWith(fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (isDemo) ...[const SizedBox(width: 8), const DemoBadge()],
          const SizedBox(width: 4),
          const Icon(
            Icons.chevron_right_rounded,
            color: AppColors.textSecondary,
          ),
        ],
      ),
    ),
  );
}
