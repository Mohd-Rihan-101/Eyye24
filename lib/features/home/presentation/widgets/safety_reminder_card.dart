import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/brand_decor.dart';
import '../../../safety_reminder/domain/safety_reminder.dart';

/// Home's Safety Reminder card — a warm cream feature card (the website's
/// `#FFF8E1` section color) with a soft yellow accent.
///
/// Reflects the locally saved [reminder]: before the first save it invites
/// the user to set one; afterwards it shows the interval and next check-in
/// (or that the reminder is off) and the action becomes "Edit Reminder".
/// [onSetReminder] opens the Safety Reminder screen in both cases.
class SafetyReminderCard extends StatelessWidget {
  const SafetyReminderCard({
    super.key,
    required this.reminder,
    required this.onSetReminder,
  });

  final SafetyReminder reminder;
  final VoidCallback onSetReminder;

  String get _summary {
    if (!reminder.isConfigured) return 'Set your first reminder';
    if (!reminder.enabled) return 'Reminder is turned off';
    final next = reminder.nextCheckInAt;
    return next == null
        ? reminder.interval.label
        : '${reminder.interval.label} · Next check-in '
              '${formatCheckInTime(next)}';
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      tone: AppCardTone.cream,
      radius: 28,
      padding: const EdgeInsets.all(20),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: -52,
            right: -52,
            child: BrandOrb(
              size: 96,
              color: AppColors.accentYellow.withValues(alpha: 0.28),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const AppIconBadge(
                    icon: Icons.notifications_rounded,
                    background: AppColors.surface,
                    foreground: AppColors.warning,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Safety Reminder',
                          style: AppTextStyles.titleMedium.copyWith(
                            fontSize: 17,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Stay connected with regular check-ins.',
                          style: AppTextStyles.bodySmall.copyWith(height: 1.4),
                        ),
                      ],
                    ),
                  ),
                  if (reminder.isActive) ...[
                    const SizedBox(width: 8),
                    const AppBadge(
                      label: 'Active',
                      color: AppColors.successSoft,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.calendar_month_outlined,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _summary,
                      style: AppTextStyles.bodySmall.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              AppButton(
                label: reminder.isConfigured ? 'Edit Reminder' : 'Set Reminder',
                onPressed: onSetReminder,
                variant: AppButtonVariant.outlined,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
