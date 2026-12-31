import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_feature_placeholder.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/app_screen_intro.dart';
import '../../../../core/widgets/app_selectable_chip.dart';
import '../../domain/safety_reminder.dart';
import '../providers/safety_reminder_controller.dart';

/// Safety Reminder setup: enable, pick an interval, save, and check in.
///
/// Everything shown comes from the server ([safetyReminderProvider]): the
/// toggle and interval are a draft until "Save Reminder", which saves
/// optimistically and returns (a failure rolls back and says why). While
/// the backend answers `404` the screen says the feature is not available
/// yet and offers nothing.
class SafetyReminderScreen extends ConsumerStatefulWidget {
  const SafetyReminderScreen({super.key});

  @override
  ConsumerState<SafetyReminderScreen> createState() =>
      _SafetyReminderScreenState();
}

class _SafetyReminderScreenState extends ConsumerState<SafetyReminderScreen> {
  bool? _enabled;
  ReminderInterval? _interval;

  @override
  void initState() {
    super.initState();
    // Opening the screen (e.g. from a reminder notification) shows the
    // server's current state, not the one loaded at app start.
    Future.microtask(() {
      if (!mounted) return;
      if (ref.read(safetyReminderProvider).hasValue) {
        unawaited(ref.read(safetyReminderProvider.notifier).refresh());
      }
    });
  }

  Future<void> _save() async {
    final enabled = _enabled;
    final interval = _interval;
    if (enabled == null || interval == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final saving = ref
        .read(safetyReminderProvider.notifier)
        .save(enabled: enabled, interval: interval);
    // Optimistic: Home's card already shows the new settings.
    unawaited(Navigator.of(context).maybePop());
    final message = _saveMessage(await saving);
    if (message == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _checkIn() async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref.read(safetyReminderProvider.notifier).checkIn();
    final message = _checkInMessage(result);
    if (message == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(safetyReminderProvider);
    final value = async.value;
    final notifier = ref.read(safetyReminderProvider.notifier);

    if (value == null) {
      return AppScaffold(
        title: 'Safety Reminder',
        body: async.hasError
            ? AppErrorView(
                message: _loadErrorMessage(async.error),
                onRetry: notifier.refresh,
              )
            : const AppLoader(),
      );
    }
    if (value.notAvailable) {
      return const AppScaffold(
        title: 'Safety Reminder',
        body: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(24),
            child: AppFeaturePlaceholder(
              icon: Icons.notifications_paused_outlined,
              title: "Safety Reminder isn't available yet",
              message:
                  'It is still being set up on our servers. Please check '
                  'back after the next update.',
              badgeLabel: 'Not available yet',
            ),
          ),
        ),
      );
    }
    final reminder = value.reminder;
    if (reminder == null) {
      return const AppScaffold(title: 'Safety Reminder', body: AppLoader());
    }

    // First-time setup starts switched on so saving is a single step.
    final enabled = _enabled ??= reminder.isConfigured
        ? reminder.enabled
        : true;
    final interval = _interval ??= reminder.interval;
    final hasChanges =
        !reminder.isConfigured ||
        reminder.enabled != enabled ||
        reminder.interval != interval;
    final now = ref.watch(safetyReminderClockProvider)();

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
                        value: enabled,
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
                  ignoring: !enabled,
                  child: Opacity(
                    opacity: enabled ? 1 : 0.45,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final option in ReminderInterval.values)
                          AppSelectableChip(
                            label: option.label,
                            selected: option == interval,
                            onTap: () => setState(() => _interval = option),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                _StatusCard(
                  reminder: reminder,
                  status: reminder.statusAt(now),
                  isSaving: value.isSaving,
                  isCheckingIn: value.isCheckingIn,
                  hasPendingCheckIn: value.pendingCheckIn != null,
                  onCheckIn: _checkIn,
                ),
                for (final notice in _notices(value, reminder, now)) ...[
                  const SizedBox(height: 12),
                  notice,
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: AppButton(
              label: 'Save Reminder',
              isLoading: value.isSaving,
              onPressed: hasChanges && !value.isSaving ? _save : null,
            ),
          ),
        ],
      ),
    );
  }

  /// Status lines under the card: offline copy, a queued check-in, and what
  /// happens next for the current status. All true for the backend as
  /// documented (reminder push at `next_due_at`, circle alert after the
  /// grace period).
  List<Widget> _notices(
    SafetyReminderState value,
    SafetyReminder reminder,
    DateTime now,
  ) {
    final grace = reminder.graceMinutes;
    final pending = value.pendingCheckIn;
    return [
      if (value.isStale)
        const AppNotice(
          icon: Icons.cloud_off_rounded,
          tone: AppCardTone.surface,
          message: "Can't reach the server. Showing your last saved reminder.",
        ),
      if (pending != null && !value.isCheckingIn)
        AppNotice(
          icon: Icons.schedule_send_rounded,
          tone: AppCardTone.warning,
          message:
              'Your check-in from ${formatCheckInTime(pending.pressedAt, now: now)} '
              "hasn't been sent yet. It will be sent when you're back online.",
        ),
      if (reminder.enabled)
        switch (reminder.statusAt(now)) {
          SafetyReminderStatus.due => AppNotice(
            icon: Icons.alarm_rounded,
            tone: AppCardTone.warning,
            message:
                'Your check-in is due. If you do not check in within $grace '
                'minutes of the due time, your Safe Circle will be alerted.',
          ),
          SafetyReminderStatus.missed => AppNotice(
            icon: Icons.warning_amber_rounded,
            tone: AppCardTone.warning,
            message: reminder.missedAlertSentAt != null
                ? 'Your Safe Circle was alerted that you missed a check-in. '
                      'Check in to let them know you are safe.'
                : 'You missed your check-in. Check in now.',
          ),
          _ => AppNotice(
            icon: Icons.notifications_active_outlined,
            tone: AppCardTone.surface,
            message:
                'You will get a notification when it is time to check in. '
                'If you do not respond within $grace minutes, your Safe '
                'Circle is alerted.',
          ),
        },
    ];
  }
}

String _loadErrorMessage(Object? error) => switch (error) {
  NetworkException() || RequestTimeoutException() =>
    "You're offline. Connect to the internet to load your Safety Reminder.",
  UnauthorizedException() => 'Your session has expired. Please log in again.',
  _ => "Couldn't load your Safety Reminder.",
};

String? _saveMessage(SafetyReminderResult result) => switch (result.outcome) {
  SafetyReminderOutcome.saved || SafetyReminderOutcome.busy => null,
  SafetyReminderOutcome.offline =>
    "You're offline. Your reminder was not saved.",
  SafetyReminderOutcome.invalid =>
    result.message ?? 'Those settings were not accepted.',
  SafetyReminderOutcome.notAvailable => "Safety Reminder isn't available yet.",
  SafetyReminderOutcome.sessionExpired =>
    'Your session has expired. Please log in again.',
  _ => "Couldn't save your reminder. Please try again.",
};

String? _checkInMessage(SafetyReminderResult result) =>
    switch (result.outcome) {
      SafetyReminderOutcome.checkedIn => "Checked in. You're marked safe.",
      SafetyReminderOutcome.alreadyCheckedIn => 'Check-in already recorded.',
      SafetyReminderOutcome.queued =>
        "Couldn't reach the server. Your check-in will be sent when "
            "you're back online.",
      SafetyReminderOutcome.reminderOff =>
        'Your reminder is off, so there is nothing to check in for.',
      SafetyReminderOutcome.invalid =>
        'The check-in was not accepted. Please try again.',
      SafetyReminderOutcome.notAvailable =>
        "Safety Reminder isn't available yet.",
      SafetyReminderOutcome.sessionExpired =>
        'Your session has expired. Please log in again.',
      SafetyReminderOutcome.busy => null,
      _ => "Couldn't check in. Please try again.",
    };

/// Saved reminder status: state, next check-in, last check-in, and the
/// check-in button.
class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.reminder,
    required this.status,
    required this.isSaving,
    required this.isCheckingIn,
    required this.hasPendingCheckIn,
    required this.onCheckIn,
  });

  final SafetyReminder reminder;
  final SafetyReminderStatus status;
  final bool isSaving;
  final bool isCheckingIn;
  final bool hasPendingCheckIn;
  final VoidCallback onCheckIn;

  @override
  Widget build(BuildContext context) {
    final (statusLabel, statusColor) = !reminder.isConfigured
        ? ('Not set', AppColors.surfaceAlt)
        : switch (status) {
            SafetyReminderStatus.off => ('Off', AppColors.surfaceAlt),
            SafetyReminderStatus.ok => ('Active', AppColors.successSoft),
            SafetyReminderStatus.due => ('Check-in due', AppColors.warningSoft),
            SafetyReminderStatus.missed => ('Missed', AppColors.errorSoft),
          };
    final next = reminder.nextCheckInAt;
    final overdue =
        status == SafetyReminderStatus.due ||
        status == SafetyReminderStatus.missed;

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
            value: next != null
                ? formatCheckInTime(next)
                : (isSaving && reminder.enabled ? 'Saving…' : '—'),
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
              label: hasPendingCheckIn
                  ? 'Send Check-In Again'
                  : overdue
                  ? 'Check In Now'
                  : "I'm Safe — Check In",
              icon: Icons.check_circle_outline_rounded,
              variant: overdue
                  ? AppButtonVariant.primary
                  : AppButtonVariant.outlined,
              isLoading: isCheckingIn,
              onPressed: isSaving ? null : onCheckIn,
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
