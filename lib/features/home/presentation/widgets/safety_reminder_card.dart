import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/brand_decor.dart';
import '../../../safety_reminder/domain/safety_reminder.dart';
import '../../../safety_reminder/presentation/providers/safety_reminder_controller.dart';

/// Home's Safety Reminder card — a warm cream feature card (the website's
/// `#FFF8E1` section color) with a soft yellow accent.
///
/// Reflects the SERVER's reminder ([state] from `safetyReminderProvider`):
/// before the first save it invites the user to set one; afterwards it
/// shows the interval and next check-in (or that the reminder is off, due
/// or missed) and the action becomes "Edit Reminder". Nothing is shown in
/// place of a reminder that has not loaded: loading says so, a failed load
/// offers [onRetry], and a backend without the feature (`404`) says it is
/// not available yet. [onSetReminder] opens the Safety Reminder screen.
class SafetyReminderCard extends StatelessWidget {
  const SafetyReminderCard({
    super.key,
    required this.state,
    required this.onSetReminder,
    this.onRetry,
    this.now,
  });

  final AsyncValue<SafetyReminderState> state;
  final VoidCallback onSetReminder;
  final VoidCallback? onRetry;

  /// Reference time for due / missed; defaults to the current time.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final value = state.value;
    final reminder = value?.reminder;
    final status = reminder?.statusAt(now ?? DateTime.now());
    final failed = value == null && state.hasError;
    final unavailable = value?.notAvailable ?? false;

    final String summary;
    if (failed) {
      summary = "Couldn't load your reminder";
    } else if (unavailable) {
      summary = "Safety Reminder isn't available yet";
    } else if (reminder == null) {
      summary = 'Loading your reminder…';
    } else if (value!.pendingCheckIn != null && !value.isCheckingIn) {
      summary = 'Check-in waiting to be sent';
    } else if (!reminder.isConfigured) {
      summary = 'Set your first reminder';
    } else if (!reminder.enabled) {
      summary = 'Reminder is turned off';
    } else if (status == SafetyReminderStatus.missed) {
      summary = 'Missed check-in · Check in now';
    } else if (status == SafetyReminderStatus.due) {
      summary = 'Check-in due now';
    } else {
      final next = reminder.nextCheckInAt;
      summary = next == null
          ? reminder.interval.label
          : '${reminder.interval.label} · Next check-in '
                '${formatCheckInTime(next, now: now)}';
    }
    final stale = value?.isStale ?? false;

    final (String, Color)? badge = reminder == null || !reminder.enabled
        ? null
        : switch (status) {
            SafetyReminderStatus.missed => ('Missed', AppColors.errorSoft),
            SafetyReminderStatus.due => ('Check-in due', AppColors.warningSoft),
            _ => ('Active', AppColors.successSoft),
          };

    final Widget action;
    if (failed) {
      action = AppButton(
        label: 'Retry',
        onPressed: onRetry,
        variant: AppButtonVariant.outlined,
      );
    } else {
      action = AppButton(
        label: reminder?.isConfigured ?? false
            ? 'Edit Reminder'
            : 'Set Reminder',
        onPressed: reminder == null ? null : onSetReminder,
        variant: AppButtonVariant.outlined,
      );
    }

    return _buildCard(
      summary: stale ? '$summary (offline)' : summary,
      badge: badge,
      action: action,
    );
  }

  Widget _buildCard({
    required String summary,
    required (String, Color)? badge,
    required Widget action,
  }) {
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
                  if (badge != null) ...[
                    const SizedBox(width: 8),
                    AppBadge(label: badge.$1, color: badge.$2),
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
                      summary,
                      style: AppTextStyles.bodySmall.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              action,
            ],
          ),
        ],
      ),
    );
  }
}
