import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/app_screen_intro.dart';
import '../../../../core/widgets/app_selectable_chip.dart';
import '../../domain/safety_reminder.dart';
import '../providers/safety_reminder_controller.dart';

/// Safety Reminder setup: enable, pick an interval, save.
///
/// UI/local state only — settings live in [safetyReminderProvider] for this
/// app session and no real notification is scheduled yet (the screen says
/// so). The toggle and interval are a draft until "Save Reminder".
class SafetyReminderScreen extends ConsumerStatefulWidget {
  const SafetyReminderScreen({super.key});

  @override
  ConsumerState<SafetyReminderScreen> createState() =>
      _SafetyReminderScreenState();
}

class _SafetyReminderScreenState extends ConsumerState<SafetyReminderScreen> {
  late bool _enabled;
  late ReminderInterval _interval;

  @override
  void initState() {
    super.initState();
    final saved = ref.read(safetyReminderProvider);
    // First-time setup starts switched on so saving is a single step.
    _enabled = saved.isConfigured ? saved.enabled : true;
    _interval = saved.interval;
  }

  void _save() {
    ref
        .read(safetyReminderProvider.notifier)
        .save(enabled: _enabled, interval: _interval);
    // Home's Safety Reminder card shows the saved state, so no extra
    // confirmation is needed here.
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(safetyReminderProvider);
    final hasChanges =
        !saved.isConfigured ||
        saved.enabled != _enabled ||
        saved.interval != _interval;

    return AppScaffold(
      title: 'Safety Reminder',
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              children: [
                const AppScreenIntro(
                  icon: Icons.notifications_rounded,
                  iconBackground: AppColors.warningSoft,
                  iconColor: AppColors.warning,
                  message: 'Stay connected with regular check-ins.',
                ),
                const SizedBox(height: 20),
                AppCard(
                  radius: 20,
                  padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Enable Safety Reminder',
                              style: AppTextStyles.titleMedium.copyWith(
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Get a regular prompt to confirm you are safe.',
                              style: AppTextStyles.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: _enabled,
                        activeTrackColor: AppColors.primary,
                        onChanged: (value) => setState(() => _enabled = value),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Text('Reminder interval', style: AppTextStyles.titleMedium),
                const SizedBox(height: 12),
                // Dimmed and non-interactive while the reminder is off.
                IgnorePointer(
                  ignoring: !_enabled,
                  child: Opacity(
                    opacity: _enabled ? 1 : 0.45,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final interval in ReminderInterval.values)
                          AppSelectableChip(
                            label: interval.label,
                            selected: interval == _interval,
                            onTap: () => setState(() => _interval = interval),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                _StatusCard(
                  reminder: saved,
                  onCheckIn: () =>
                      ref.read(safetyReminderProvider.notifier).checkIn(),
                ),
                const SizedBox(height: 12),
                const AppNotice(
                  message:
                      'Your schedule is kept in the app for now. Reminder '
                      'notifications are not sent yet.',
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: AppButton(
              label: 'Save Reminder',
              onPressed: hasChanges ? _save : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// Saved reminder status: state, next check-in, last response.
class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.reminder, required this.onCheckIn});

  final SafetyReminder reminder;
  final VoidCallback onCheckIn;

  @override
  Widget build(BuildContext context) {
    final (statusLabel, statusColor) = !reminder.isConfigured
        ? ('Not set', AppColors.surfaceAlt)
        : reminder.enabled
        ? ('Active', AppColors.successSoft)
        : ('Off', AppColors.surfaceAlt);

    return AppCard(
      tone: AppCardTone.cream,
      radius: 20,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Current reminder',
                  style: AppTextStyles.titleMedium.copyWith(fontSize: 15),
                ),
              ),
              AppBadge(label: statusLabel, color: statusColor),
            ],
          ),
          const SizedBox(height: 14),
          _StatusRow(
            icon: Icons.repeat_rounded,
            label: 'Interval',
            value: reminder.isActive ? reminder.interval.label : '—',
          ),
          const SizedBox(height: 10),
          _StatusRow(
            icon: Icons.schedule_rounded,
            label: 'Next check-in',
            value: reminder.nextCheckInAt == null
                ? '—'
                : formatCheckInTime(reminder.nextCheckInAt!),
          ),
          const SizedBox(height: 10),
          _StatusRow(
            icon: Icons.verified_user_outlined,
            label: 'Last check-in',
            value: reminder.lastCheckInAt == null
                ? 'No check-ins yet'
                : formatCheckInTime(reminder.lastCheckInAt!),
          ),
          if (reminder.isActive) ...[
            const SizedBox(height: 14),
            AppButton(
              label: "I'm Safe — Check In",
              icon: Icons.check_circle_outline_rounded,
              variant: AppButtonVariant.outlined,
              onPressed: onCheckIn,
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: AppColors.textSecondary),
        const SizedBox(width: 10),
        Text(label, style: AppTextStyles.bodySmall),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: AppTextStyles.bodyMedium.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
