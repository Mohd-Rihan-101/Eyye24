import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../domain/screen_time_access.dart';
import '../utils/screen_time_format.dart';

/// Explains what Screen Time reads and asks for explicit consent.
class ScreenTimeConsentCard extends StatelessWidget {
  const ScreenTimeConsentCard({
    super.key,
    required this.platform,
    required this.consent,
    required this.access,
    required this.onAgree,
    required this.onOpenSystemSettings,
  });

  final ScreenTimePlatform platform;
  final ScreenTimeConsent consent;
  final ScreenTimeAccess? access;
  final VoidCallback onAgree;
  final VoidCallback onOpenSystemSettings;

  @override
  Widget build(BuildContext context) {
    final ios = platform == ScreenTimePlatform.ios;
    final withdrawn = consent.withdrawnAt != null;
    final points = ios
        ? const [
            (
              Icons.insights_rounded,
              'See how long you use apps on this iPhone each day and week.',
            ),
            (
              Icons.lock_rounded,
              'Apple shows the report inside a protected Screen Time view. '
                  'EYYE24 cannot read, save or upload your app usage.',
            ),
            (
              Icons.notifications_active_outlined,
              'Optional: get a notification when chosen apps reach your daily '
                  'limit. Nothing is blocked.',
            ),
          ]
        : const [
            (
              Icons.insights_rounded,
              'See how long you use apps on this phone each day and compare '
                  'it with your daily limit.',
            ),
            (
              Icons.apps_rounded,
              'EYYE24 reads only which apps were open and for how long, from '
                  "Android's usage statistics. Its own use isn't counted.",
            ),
            (
              Icons.phonelink_lock_rounded,
              'Kept on this phone. Nothing is uploaded — EYYE24 has no Screen '
                  'Time server yet.',
            ),
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (withdrawn) ...[
          AppNotice(
            tone: AppCardTone.success,
            icon: Icons.check_circle_rounded,
            message: ios
                ? 'Screen Time consent withdrawn. Limit alerts were stopped and '
                      'Screen Time access was removed.'
                : 'Screen Time consent withdrawn. EYYE24 has stopped reading '
                      'usage and deleted the saved copy.',
          ),
          if (!ios && access == ScreenTimeAccess.granted) ...[
            const SizedBox(height: 10),
            const AppNotice(
              message:
                  'Usage Access is still on in Android settings. Only you can '
                  'turn it off there.',
            ),
            const SizedBox(height: 8),
            AppButton(
              label: 'Turn off Usage Access',
              variant: AppButtonVariant.outlined,
              icon: Icons.settings_rounded,
              onPressed: onOpenSystemSettings,
            ),
          ],
          const SizedBox(height: 20),
        ],
        AppCard(
          radius: 24,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Turn on Screen Time', style: AppTextStyles.titleLarge),
              const SizedBox(height: 14),
              for (final (icon, text) in points) ...[
                _Point(icon: icon, text: text),
                const SizedBox(height: 12),
              ],
              const _Point(
                icon: Icons.block_rounded,
                text:
                    'Never collected: screen contents, screenshots, messages, '
                    'keystrokes, passwords or browsing history.',
              ),
              const SizedBox(height: 12),
              _Point(
                icon: Icons.undo_rounded,
                text: ios
                    ? 'You can withdraw at any time on this screen.'
                    : 'You can withdraw at any time on this screen, and turn '
                          'off Usage Access in Android settings.',
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AppButton(label: 'I agree — continue', onPressed: onAgree),
      ],
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 20, color: AppColors.primary),
      const SizedBox(width: 10),
      Expanded(child: Text(text, style: AppTextStyles.bodyMedium)),
    ],
  );
}

/// Asks for the platform permission after consent.
class ScreenTimeAccessCard extends StatelessWidget {
  const ScreenTimeAccessCard({
    super.key,
    required this.platform,
    required this.access,
    required this.onRequest,
    this.message,
  });

  final ScreenTimePlatform platform;
  final ScreenTimeAccess? access;
  final void Function({bool child}) onRequest;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final ios = platform == ScreenTimePlatform.ios;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          radius: 24,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const AppIconBadge(
                    icon: Icons.lock_open_rounded,
                    background: AppColors.navySoft,
                    foreground: AppColors.navy,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      ios ? 'Allow Screen Time access' : 'Allow Usage Access',
                      style: AppTextStyles.titleLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                ios
                    ? 'Apple asks for your permission (Face ID or passcode) '
                          'before EYYE24 can show your Screen Time report.'
                    : 'Android keeps this permission in Settings. On the next '
                          'screen, choose EYYE24 and turn on "Permit usage '
                          'access", then come back — EYYE24 checks '
                          'automatically.',
                style: AppTextStyles.bodyMedium,
              ),
              if (ios) ...[
                const SizedBox(height: 10),
                Text(
                  "Child's iPhone uses Apple Family Sharing: a parent or "
                  'guardian in your Apple family approves on that iPhone. '
                  'Being in an EYYE24 Safe Circle does not make someone part '
                  'of your Apple family.',
                  style: AppTextStyles.bodySmall,
                ),
              ],
            ],
          ),
        ),
        if (access == ScreenTimeAccess.denied && ios) ...[
          const SizedBox(height: 12),
          const AppNotice(
            message: 'Screen Time access was not allowed. You can try again.',
          ),
        ],
        if (message != null) ...[
          const SizedBox(height: 12),
          AppNotice(message: message!),
        ],
        const SizedBox(height: 16),
        if (ios) ...[
          AppButton(
            label: 'Use on my iPhone',
            onPressed: () => onRequest(child: false),
          ),
          const SizedBox(height: 10),
          AppButton(
            label: "Child's iPhone (Apple Family Sharing)",
            variant: AppButtonVariant.outlined,
            onPressed: () => onRequest(child: true),
          ),
        ] else
          AppButton(
            label: 'Open Usage Access settings',
            icon: Icons.settings_rounded,
            onPressed: () => onRequest(child: false),
          ),
      ],
    );
  }
}

/// "Updated at", stale snapshot and backend sync status.
class ScreenTimeStatusStrip extends StatelessWidget {
  const ScreenTimeStatusStrip({
    super.key,
    this.updatedAt,
    this.isStale = false,
    this.sync,
  });

  final DateTime? updatedAt;
  final bool isStale;
  final ScreenTimeSyncStatus? sync;

  @override
  Widget build(BuildContext context) {
    final syncText = switch (sync?.state) {
      ScreenTimeSyncState.notConnected =>
        'Not uploaded — kept on this phone (no Screen Time server yet).',
      ScreenTimeSyncState.unsupportedOnPlatform =>
        "Stays on this iPhone — Apple doesn't let apps export Screen Time.",
      ScreenTimeSyncState.synced =>
        'Synced ${formatClock(sync!.lastSyncedAt ?? DateTime.now())}.',
      ScreenTimeSyncState.failed => "Couldn't sync — will retry next refresh.",
      null => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isStale && updatedAt != null) ...[
          AppNotice(
            tone: AppCardTone.warning,
            icon: Icons.history_rounded,
            message:
                'Showing saved data from ${formatDateTime(updatedAt!)} — the '
                'latest usage could not be read.',
          ),
          const SizedBox(height: 8),
        ],
        Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            if (updatedAt != null && !isStale)
              _StatusItem(
                key: const ValueKey('screen-time-updated'),
                icon: Icons.schedule_rounded,
                text: 'Updated ${formatClock(updatedAt!)}',
              ),
            if (syncText != null)
              _StatusItem(
                key: const ValueKey('screen-time-sync'),
                icon: sync!.state == ScreenTimeSyncState.failed
                    ? Icons.sync_problem_rounded
                    : Icons.cloud_off_rounded,
                text: syncText,
              ),
          ],
        ),
      ],
    );
  }
}

class _StatusItem extends StatelessWidget {
  const _StatusItem({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 1),
        child: Icon(icon, size: 15, color: AppColors.textSecondary),
      ),
      const SizedBox(width: 5),
      Flexible(
        child: Text(
          text,
          style: AppTextStyles.bodySmall.copyWith(fontSize: 12),
        ),
      ),
    ],
  );
}

/// Builds Apple's DeviceActivityReport (hosted natively). Overridable so
/// tests don't create a real platform view.
final iosScreenTimeReportViewBuilderProvider =
    Provider<Widget Function(String period)>(
      (ref) =>
          (period) => UiKitView(
            key: ValueKey('ios-report-$period'),
            viewType: 'com.eyye24.app/screen_time_report',
            creationParams: {'period': period},
            creationParamsCodec: const StandardMessageCodec(),
          ),
    );

/// Apple's on-device Screen Time report, shown as-is. EYYE24 never sees the
/// figures inside it.
class IosScreenTimeReportView extends ConsumerWidget {
  const IosScreenTimeReportView({super.key, required this.period});

  /// "day" or "week".
  final String period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppCard(
      radius: 24,
      padding: EdgeInsets.zero,
      child: SizedBox(
        height: 520,
        child: ref.watch(iosScreenTimeReportViewBuilderProvider)(period),
      ),
    );
  }
}

/// iPhone daily-limit alerts through DeviceActivity threshold events.
class IosLimitAlertsCard extends StatelessWidget {
  const IosLimitAlertsCard({
    super.key,
    required this.alerts,
    required this.dailyLimit,
    required this.onPick,
    required this.onStart,
    required this.onStop,
  });

  final IosLimitAlerts alerts;
  final Duration dailyLimit;
  final VoidCallback onPick;
  final VoidCallback onStart;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final s = alerts.selection;
    String count(int n, String one, String many) => '$n ${n == 1 ? one : many}';
    final selectionText = s.isEmpty
        ? 'No apps or categories chosen yet.'
        : [
            if (s.applications > 0) count(s.applications, 'app', 'apps'),
            if (s.categories > 0) count(s.categories, 'category', 'categories'),
            if (s.webDomains > 0) count(s.webDomains, 'website', 'websites'),
          ].join(', ');
    return AppCard(
      radius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Limit alerts', style: AppTextStyles.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Get a notification when the apps you choose reach your daily '
            'limit. Nothing is blocked.',
            style: AppTextStyles.bodySmall,
          ),
          const SizedBox(height: 12),
          Text(
            selectionText,
            key: const ValueKey('ios-selection'),
            style: AppTextStyles.bodyMedium.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if (alerts.isMonitoring) ...[
            const SizedBox(height: 4),
            Text(
              'Alerts on at ${formatUsageShort(alerts.threshold!)} a day.',
              key: const ValueKey('ios-alerts-on'),
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.success),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              TextButton(onPressed: onPick, child: const Text('Choose apps')),
              if (alerts.isMonitoring)
                TextButton(
                  onPressed: onStop,
                  child: const Text('Turn off alerts'),
                )
              else
                TextButton(
                  onPressed: s.isEmpty ? null : onStart,
                  child: Text('Alert at ${formatUsageShort(dailyLimit)}'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
