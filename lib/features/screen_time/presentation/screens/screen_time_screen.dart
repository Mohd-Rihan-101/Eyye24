import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_feature_placeholder.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/demo_badge.dart';
import '../../domain/screen_time.dart';
import '../../domain/screen_time_access.dart';
import '../providers/screen_time_providers.dart';
import '../utils/screen_time_format.dart';
import '../widgets/app_usage_list.dart';
import '../widgets/daily_limit_card.dart';
import '../widgets/screen_time_state_cards.dart';
import '../widgets/screen_time_summary_card.dart';
import '../widgets/weekly_report.dart';

enum ScreenTimeView { today, week }

/// Screen Time dashboard.
///
/// * Android: real foreground-app time from UsageStatsManager, after the
///   user consents and turns on Usage Access. Re-checked on every resume.
/// * iPhone: after consent and Apple's Family Controls authorization, the
///   report is Apple's DeviceActivityReport view, shown as-is — EYYE24
///   cannot read those figures, so the Flutter summary/app list/chart are
///   not used there.
/// * Other platforms: labelled DEMO DATA in demo builds, otherwise an
///   "available on Android and iPhone" message.
///
/// The daily limit never blocks anything.
class ScreenTimeScreen extends ConsumerStatefulWidget {
  const ScreenTimeScreen({super.key});

  @override
  ConsumerState<ScreenTimeScreen> createState() => _ScreenTimeScreenState();
}

class _ScreenTimeScreenState extends ConsumerState<ScreenTimeScreen> {
  ScreenTimeView _view = ScreenTimeView.today;
  late final AppLifecycleListener _lifecycle;

  ScreenTimeController get _controller =>
      ref.read(screenTimeControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    // Usage Access is granted in system Settings: re-check on return.
    _lifecycle = AppLifecycleListener(onResume: () => _controller.refresh());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _changeLimit(Duration current, ScreenTimeState state) async {
    final chosen = await showModalBottomSheet<Duration>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => DailyLimitSheet(current: current),
    );
    if (chosen == null || chosen == current || !mounted) return;
    ref.read(screenTimeSettingsProvider.notifier).setDailyLimit(chosen);
    final sample = state.report?.isSample ?? false;
    await _controller.shareIosDailyLimit(chosen);
    if (!mounted) return;
    if (state.iosAlerts?.isMonitoring ?? false) {
      await _controller.startIosLimitAlerts(chosen);
      if (!mounted) return;
    }
    _snack(
      'Daily limit set to ${formatUsageLong(chosen)} '
      '${sample ? '(demo — no apps are blocked).' : '(no apps are blocked).'}',
    );
  }

  Future<void> _confirmWithdraw() async {
    final ios =
        ref.read(screenTimeControllerProvider).platform ==
        ScreenTimePlatform.ios;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Stop using Screen Time?'),
        content: Text(
          ios
              ? 'EYYE24 will stop limit alerts and remove its Screen Time '
                    'access on this iPhone.'
              : 'EYYE24 will stop reading app usage and delete the copy saved '
                    'on this phone. You can then turn off Usage Access in '
                    'Android settings.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Withdraw consent'),
          ),
        ],
      ),
    );
    if (ok == true) await _controller.withdrawConsent();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(screenTimeControllerProvider);
    final limit = ref.watch(
      screenTimeSettingsProvider.select((s) => s.dailyLimit),
    );
    final isSample = state.report?.isSample ?? false;

    final List<Widget> content = switch (state.phase) {
      ScreenTimePhase.checking => const [_Loading()],
      ScreenTimePhase.consentRequired => [
        ScreenTimeConsentCard(
          platform: state.platform,
          consent: state.consent,
          access: state.access,
          onAgree: _controller.grantConsent,
          onOpenSystemSettings: _controller.openSystemSettings,
        ),
      ],
      ScreenTimePhase.accessRequired => [
        ScreenTimeAccessCard(
          platform: state.platform,
          access: state.access,
          message: state.message,
          onRequest: ({bool child = false}) =>
              _controller.requestAccess(child: child),
        ),
        const SizedBox(height: 24),
        _WithdrawButton(onPressed: _confirmWithdraw),
      ],
      ScreenTimePhase.notConfigured => [
        AppFeaturePlaceholder(
          icon: Icons.hourglass_bottom_rounded,
          title: "Screen Time isn't set up in this build",
          message: state.platform == ScreenTimePlatform.ios
              ? "This iPhone build doesn't include Apple's Screen Time "
                    '(Family Controls) capability and report extension yet.'
              : "This build doesn't include Screen Time support.",
          badgeLabel: null,
        ),
      ],
      ScreenTimePhase.unavailable => [
        AppFeaturePlaceholder(
          icon: Icons.hourglass_disabled_rounded,
          title: 'Screen Time unavailable',
          message: state.message ?? 'Screen Time is not available here.',
          badgeLabel: null,
        ),
        if (state.platform == ScreenTimePlatform.android) ...[
          const SizedBox(height: 16),
          AppButton(
            label: 'Try again',
            variant: AppButtonVariant.outlined,
            onPressed: _controller.refresh,
          ),
        ],
      ],
      ScreenTimePhase.noData => [
        const AppNotice(
          message:
              'Measured by Android on this phone. EYYE24\'s own use and the '
              'home screen are not counted.',
        ),
        const SizedBox(height: 16),
        const AppFeaturePlaceholder(
          key: ValueKey('screen-time-no-data'),
          icon: Icons.hourglass_empty_rounded,
          title: 'No usage recorded yet',
          message:
              'Android has not recorded any app use in the last 7 days. '
              'Use your phone as usual and check back later.',
          badgeLabel: null,
          centered: false,
        ),
        const SizedBox(height: 12),
        ScreenTimeStatusStrip(
          updatedAt: state.report?.generatedAt,
          sync: state.sync,
        ),
        const SizedBox(height: 24),
        _limitCard(limit, state),
        const SizedBox(height: 16),
        _WithdrawButton(onPressed: _confirmWithdraw),
      ],
      ScreenTimePhase.ready => [
        AppNotice(
          message: isSample
              ? "Sample data for preview. This is not your phone's real "
                    'activity — no usage is read from this device and no '
                    'apps are blocked.'
              : "Measured by Android on this phone. EYYE24's own use and "
                    'the home screen are not counted.',
        ),
        if (!isSample) ...[
          const SizedBox(height: 10),
          ScreenTimeStatusStrip(
            updatedAt: state.report!.generatedAt,
            isStale: state.isStale,
            sync: state.sync,
          ),
        ],
        const SizedBox(height: 18),
        _ViewSwitcher(
          value: _view,
          onChanged: (view) => setState(() => _view = view),
        ),
        const SizedBox(height: 18),
        switch (_view) {
          ScreenTimeView.today => _TodaySection(
            report: state.report!,
            dailyLimit: limit,
            now: ref.read(screenTimeClockProvider)(),
          ),
          ScreenTimeView.week => _WeekSection(
            report: state.report!,
            dailyLimit: limit,
          ),
        },
        const SizedBox(height: 24),
        _limitCard(limit, state),
        if (!isSample) ...[
          const SizedBox(height: 16),
          _WithdrawButton(onPressed: _confirmWithdraw),
        ],
      ],
      ScreenTimePhase.iosReport => [
        const AppNotice(
          message:
              'Apple shows this report inside a protected Screen Time view. '
              "EYYE24 can't read, save or upload these figures.",
        ),
        const SizedBox(height: 10),
        ScreenTimeStatusStrip(sync: state.sync),
        const SizedBox(height: 18),
        _ViewSwitcher(
          value: _view,
          onChanged: (view) => setState(() => _view = view),
        ),
        const SizedBox(height: 18),
        IosScreenTimeReportView(
          period: _view == ScreenTimeView.today ? 'day' : 'week',
        ),
        const SizedBox(height: 24),
        _limitCard(limit, state),
        const SizedBox(height: 12),
        IosLimitAlertsCard(
          alerts: state.iosAlerts ?? const IosLimitAlerts(),
          dailyLimit: limit,
          onPick: _controller.pickIosActivities,
          onStart: () async {
            final ok = await _controller.startIosLimitAlerts(limit);
            if (mounted) {
              _snack(
                ok
                    ? 'Limit alerts on at ${formatUsageShort(limit)} a day.'
                    : "Limit alerts couldn't be started.",
              );
            }
          },
          onStop: _controller.stopIosLimitAlerts,
        ),
        const SizedBox(height: 16),
        _WithdrawButton(onPressed: _confirmWithdraw),
      ],
    };

    final list = ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        _Header(platform: state.platform, isSample: isSample),
        const SizedBox(height: 14),
        ...content,
      ],
    );

    return AppScaffold(
      title: 'Screen Time',
      actions: isSample
          ? const [
              Padding(
                padding: EdgeInsets.only(right: 16),
                child: Center(child: DemoBadge(label: 'DEMO DATA')),
              ),
            ]
          : null,
      body: state.phase == ScreenTimePhase.ready && !isSample
          ? RefreshIndicator(onRefresh: _controller.refresh, child: list)
          : list,
    );
  }

  Widget _limitCard(Duration limit, ScreenTimeState state) => DailyLimitCard(
    dailyLimit: limit,
    isSample: state.report?.isSample ?? false,
    note: switch (state.platform) {
      ScreenTimePlatform.ios =>
        'Used for limit alerts. No apps are blocked or restricted.',
      ScreenTimePlatform.android =>
        "Compared with this phone's measured usage. No apps are blocked.",
      ScreenTimePlatform.unsupported =>
        'Saved on this device only. No apps are blocked or restricted.',
    },
    onChange: () => _changeLimit(limit, state),
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.platform, required this.isSample});

  final ScreenTimePlatform platform;
  final bool isSample;

  @override
  Widget build(BuildContext context) {
    final device = isSample
        ? 'Sample device'
        : switch (platform) {
            ScreenTimePlatform.android => 'This phone',
            ScreenTimePlatform.ios => 'This iPhone',
            ScreenTimePlatform.unsupported => 'This device',
          };
    return Row(
      children: [
        const AppIconBadge(
          icon: Icons.hourglass_bottom_rounded,
          size: AppIconBadgeSize.large,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Monitor daily device usage.',
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(
                    Icons.smartphone_rounded,
                    size: 16,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      device,
                      style: AppTextStyles.bodySmall.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WithdrawButton extends StatelessWidget {
  const _WithdrawButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Center(
    child: TextButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.privacy_tip_outlined, size: 18),
      label: const Text('Stop using Screen Time'),
    ),
  );
}

/// Today / This Week segmented control.
class _ViewSwitcher extends StatelessWidget {
  const _ViewSwitcher({required this.value, required this.onChanged});

  final ScreenTimeView value;
  final ValueChanged<ScreenTimeView> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget segment(ScreenTimeView view, String label) {
      final selected = view == value;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChanged(view),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: selected ? AppColors.surface : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
                border: selected ? Border.all(color: AppColors.border) : null,
              ),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: [
          segment(ScreenTimeView.today, 'Today'),
          segment(ScreenTimeView.week, 'This Week'),
        ],
      ),
    );
  }
}

class _TodaySection extends StatelessWidget {
  const _TodaySection({
    required this.report,
    required this.dailyLimit,
    required this.now,
  });

  final ScreenTimeReport report;
  final Duration dailyLimit;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final summary = ScreenTimeSummary.fromApps(
      report.todayApps,
      dailyLimit: dailyLimit,
    );
    // A saved report from an earlier day is that day's figures, not today's.
    final isToday = report.isSample || report.isFromDay(now);
    final g = report.generatedAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(
          isToday
              ? 'Today\'s screen time'
              : 'Screen time on ${formatDateTime(g).split(',').first} (saved)',
        ),
        const SizedBox(height: 12),
        ScreenTimeSummaryCard(
          summary: summary,
          usedLabel: isToday ? 'Used today' : 'Used that day',
        ),
        const SizedBox(height: 24),
        _SectionTitle(
          'App usage',
          trailing: 'Total ${formatUsageShort(summary.totalUsage)}',
        ),
        const SizedBox(height: 12),
        if (report.todayApps.isEmpty)
          AppCard(
            child: Text(
              'No app use recorded today yet.',
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          )
        else
          AppUsageList(apps: report.todayApps),
      ],
    );
  }
}

class _WeekSection extends StatelessWidget {
  const _WeekSection({required this.report, required this.dailyLimit});

  final ScreenTimeReport report;
  final Duration dailyLimit;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _SectionTitle(
        'Weekly report',
        trailing: report.isSample ? 'Sample week' : 'Last 7 days',
      ),
      const SizedBox(height: 12),
      WeeklyScreenTimeChart(week: report.week, dailyLimit: dailyLimit),
      const SizedBox(height: 14),
      WeeklyStats(week: report.week, dailyLimit: dailyLimit),
    ],
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(title, style: AppTextStyles.titleLarge)),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          Text(
            trailing!,
            style: AppTextStyles.bodySmall.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ],
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 48),
    child: Center(child: AppLoader()),
  );
}
