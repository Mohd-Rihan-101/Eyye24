import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../domain/screen_time.dart';
import '../utils/screen_time_format.dart';

/// Icon and accent per [AppUsageCategory]. Generic Material icons — no
/// third-party logos and no icons read from installed apps.
extension AppUsageCategoryStyle on AppUsageCategory {
  IconData get icon => switch (this) {
    AppUsageCategory.video => Icons.smart_display_rounded,
    AppUsageCategory.social => Icons.photo_camera_rounded,
    AppUsageCategory.browser => Icons.public_rounded,
    AppUsageCategory.games => Icons.sports_esports_rounded,
    AppUsageCategory.other => Icons.apps_rounded,
  };

  Color get color => switch (this) {
    AppUsageCategory.video => AppColors.primary,
    AppUsageCategory.social => AppColors.accentPink,
    AppUsageCategory.browser => AppColors.navy,
    AppUsageCategory.games => AppColors.warning,
    AppUsageCategory.other => AppColors.textSecondary,
  };

  Color get softColor => switch (this) {
    AppUsageCategory.video => AppColors.primaryLight,
    AppUsageCategory.social => AppColors.primarySoft,
    AppUsageCategory.browser => AppColors.navySoft,
    AppUsageCategory.games => AppColors.warningSoft,
    AppUsageCategory.other => AppColors.surfaceAlt,
  };
}

/// Today's usage per app: icon, name, duration, share bar and percentage.
class AppUsageList extends StatelessWidget {
  const AppUsageList({super.key, required this.apps});

  final List<AppUsage> apps;

  @override
  Widget build(BuildContext context) {
    if (apps.isEmpty) {
      return AppCard(
        child: Text(
          'No app usage recorded today.',
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      );
    }
    final total = apps.fold(Duration.zero, (sum, a) => sum + a.usage);
    return AppCard(
      radius: 24,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(
        children: [
          for (var i = 0; i < apps.length; i++) ...[
            if (i != 0) const Divider(height: 1),
            _AppUsageRow(app: apps[i], total: total),
          ],
        ],
      ),
    );
  }
}

class _AppUsageRow extends StatelessWidget {
  const _AppUsageRow({required this.app, required this.total});

  final AppUsage app;
  final Duration total;

  @override
  Widget build(BuildContext context) {
    final share = app.shareOf(total);
    final percent = (share * 100).round();
    return Padding(
      key: ValueKey('app-usage-${app.id}'),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          AppIconBadge(
            icon: app.category.icon,
            size: AppIconBadgeSize.small,
            background: app.category.softColor,
            foreground: app.category.color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        app.name,
                        style: AppTextStyles.titleMedium.copyWith(fontSize: 15),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      formatUsageShort(app.usage),
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: share,
                          minHeight: 6,
                          color: app.category.color,
                          backgroundColor: AppColors.surfaceAlt,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 38,
                      child: Text(
                        '$percent%',
                        textAlign: TextAlign.end,
                        style: AppTextStyles.bodySmall.copyWith(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
