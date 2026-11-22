import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/demo_badge.dart';
import '../../domain/screen_time.dart';
import '../utils/screen_time_format.dart';

/// The daily limit with a Change action. Informational: no app is blocked
/// or restricted.
class DailyLimitCard extends StatelessWidget {
  const DailyLimitCard({
    super.key,
    required this.dailyLimit,
    required this.onChange,
    this.isSample = false,
    this.note = 'Saved on this device only. No apps are blocked or restricted.',
  });

  final Duration dailyLimit;
  final VoidCallback onChange;

  /// Shows the DEMO SETTING badge (sample-data dashboards only).
  final bool isSample;
  final String note;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppIconBadge(
                icon: Icons.timer_outlined,
                background: AppColors.navySoft,
                foreground: AppColors.navy,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('Daily limit', style: AppTextStyles.titleMedium),
                        if (isSample) const DemoBadge(label: 'DEMO SETTING'),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${formatUsageLong(dailyLimit)} a day',
                      key: const ValueKey('daily-limit-value'),
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(onPressed: onChange, child: const Text('Change')),
            ],
          ),
          const SizedBox(height: 10),
          Text(note, style: AppTextStyles.bodySmall.copyWith(fontSize: 12)),
        ],
      ),
    );
  }
}

/// Bottom sheet listing [ScreenTimeSettings.limitOptions]; pops with the
/// chosen limit.
class DailyLimitSheet extends StatelessWidget {
  const DailyLimitSheet({super.key, required this.current});

  final Duration current;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Set daily limit', style: AppTextStyles.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Used to show remaining time. No apps are blocked.',
              style: AppTextStyles.bodySmall,
            ),
            const SizedBox(height: 12),
            for (final option in ScreenTimeSettings.limitOptions)
              _LimitOption(
                limit: option,
                selected: option == current,
                onTap: () => Navigator.of(context).pop(option),
              ),
          ],
        ),
      ),
    );
  }
}

class _LimitOption extends StatelessWidget {
  const _LimitOption({
    required this.limit,
    required this.selected,
    required this.onTap,
  });

  final Duration limit;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? AppColors.primarySoft : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? AppColors.primary : AppColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          key: ValueKey('limit-option-${limit.inHours}'),
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    formatUsageLong(limit),
                    style: AppTextStyles.bodyLarge.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected
                          ? AppColors.primaryDark
                          : AppColors.textPrimary,
                    ),
                  ),
                ),
                if (selected)
                  const Icon(
                    Icons.check_circle_rounded,
                    color: AppColors.primary,
                    size: 22,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
