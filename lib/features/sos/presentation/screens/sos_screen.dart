import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/app_selectable_chip.dart';
import '../../../../core/widgets/demo_badge.dart';
import '../../../family/presentation/providers/family_controller.dart';
import '../../../notifications/presentation/utils/notification_time.dart';
import '../providers/sos_demo_controller.dart';

const int _maxMessageLength = 200;
const int _countdownSeconds = 3;
const String _allCircles = 'All my Safe Circles';

enum _Step { compose, review, countdown, result }

/// Emergency SOS — LOCAL DEMO of the whole flow. DEVELOPMENT builds only,
/// with demo mode on and `EYYE24_SOS_API` off; never in production
/// (`resolveSosMode`). The real flow is `SosLiveScreen`.
///
/// This screen never contacts the backend, another
/// user or an emergency service: choosing a category, writing a message,
/// picking an audience, reviewing, and a cancelable countdown (the
/// accidental-trigger guard proposed in docs/UI_UX_PLAN.md, G2) end in a
/// result that says plainly that nothing was sent. The only effect is a
/// [SosDemoRecord] saved on this device.
///
/// The audience list reads the user's real families from [familyProvider]
/// but only uses their names as labels.
class SosScreen extends ConsumerStatefulWidget {
  const SosScreen({super.key});

  @override
  ConsumerState<SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends ConsumerState<SosScreen> {
  final _messageController = TextEditingController();
  _Step _step = _Step.compose;
  SosCategory? _category;
  String _audience = _allCircles;
  bool _categoryError = false;
  int _remaining = _countdownSeconds;
  Timer? _timer;
  SosDemoRecord? _result;

  @override
  void dispose() {
    _timer?.cancel();
    _messageController.dispose();
    super.dispose();
  }

  void _review() {
    if (_category == null) {
      setState(() => _categoryError = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _step = _Step.review);
  }

  void _startCountdown() {
    setState(() {
      _step = _Step.countdown;
      _remaining = _countdownSeconds;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_remaining > 1) {
        setState(() => _remaining--);
        return;
      }
      timer.cancel();
      _complete();
    });
  }

  void _cancelCountdown() {
    _timer?.cancel();
    setState(() => _step = _Step.review);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Cancelled.')));
  }

  /// The end of the demo: a local record, and nothing else.
  void _complete() {
    final record = ref
        .read(sosDemoProvider.notifier)
        .record(
          category: _category!,
          audience: _audience,
          message: _messageController.text,
        );
    setState(() {
      _result = record;
      _step = _Step.result;
    });
  }

  void _restart() {
    _messageController.clear();
    setState(() {
      _step = _Step.compose;
      _category = null;
      _audience = _allCircles;
      _categoryError = false;
      _result = null;
    });
  }

  /// Back steps through the flow instead of leaving it; during the
  /// countdown it cancels.
  void _handleBack() {
    switch (_step) {
      case _Step.review:
        setState(() => _step = _Step.compose);
      case _Step.countdown:
        _cancelCountdown();
      case _Step.compose:
      case _Step.result:
        context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final leavesScreen = _step == _Step.compose || _step == _Step.result;
    return PopScope(
      canPop: leavesScreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: AppScaffold(
        title: 'Emergency SOS',
        body: switch (_step) {
          _Step.compose => _buildCompose(),
          _Step.review => _buildReview(),
          _Step.countdown => _buildCountdown(),
          _Step.result => _buildResult(),
        },
      ),
    );
  }

  Widget _buildCompose() {
    final groups = ref.watch(familyProvider).groups;
    final history = ref.watch(sosDemoProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _DemoNotice(),
          const SizedBox(height: 20),
          Text('What is the emergency?', style: AppTextStyles.titleMedium),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final category in SosCategory.values)
                AppSelectableChip(
                  label: category.label,
                  selected: _category == category,
                  onTap: () => setState(() {
                    _category = category;
                    _categoryError = false;
                  }),
                ),
            ],
          ),
          if (_categoryError) ...[
            const SizedBox(height: 8),
            Text(
              'Choose a category',
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
            ),
          ],
          const SizedBox(height: 20),
          TextField(
            controller: _messageController,
            minLines: 2,
            maxLines: 4,
            maxLength: _maxMessageLength,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Message (optional)',
              hintText: 'Add a short note for your family',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 12),
          Text('Who should be alerted?', style: AppTextStyles.titleMedium),
          const SizedBox(height: 4),
          RadioGroup<String>(
            groupValue: _audience,
            onChanged: (value) =>
                setState(() => _audience = value ?? _allCircles),
            child: Column(
              children: [
                // A set: two families may share a name, and each option
                // needs a distinct value.
                for (final label in {
                  _allCircles,
                  for (final group in groups) group.name,
                })
                  RadioListTile<String>(
                    value: label,
                    title: Text(label, style: AppTextStyles.bodyLarge),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
              ],
            ),
          ),
          if (groups.isEmpty)
            Text(
              'You are not in a Safe Circle yet, so there is nobody to alert.',
              style: AppTextStyles.bodySmall,
            ),
          const SizedBox(height: 20),
          AppButton(
            label: 'Review Alert',
            variant: AppButtonVariant.emergency,
            onPressed: _review,
          ),
          if (history.isNotEmpty) ...[
            const SizedBox(height: 28),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Previous demo runs',
                    style: AppTextStyles.titleMedium,
                  ),
                ),
                const DemoBadge(),
              ],
            ),
            const SizedBox(height: 10),
            for (final record in history.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  radius: 18,
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      AppIconBadge(
                        icon: record.category.icon,
                        size: AppIconBadgeSize.small,
                        background: AppColors.surfaceAlt,
                        foreground: AppColors.textSecondary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '${record.category.label} · ${record.audience}',
                          style: AppTextStyles.bodyMedium,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatNotificationTime(record.createdAt),
                        style: AppTextStyles.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildSummary() {
    final message = _messageController.text.trim();
    return AppCard(
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SummaryRow(label: 'Category', value: _category!.label),
          const SizedBox(height: 12),
          _SummaryRow(label: 'Audience', value: _audience),
          const SizedBox(height: 12),
          _SummaryRow(
            label: 'Message',
            value: message.isEmpty ? 'No message' : message,
          ),
        ],
      ),
    );
  }

  Widget _buildReview() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Review your alert', style: AppTextStyles.headlineMedium),
          const SizedBox(height: 6),
          Text(
            'Check the details. After you confirm there is a '
            '$_countdownSeconds-second countdown you can still cancel.',
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          _buildSummary(),
          const SizedBox(height: 12),
          const _DemoNotice(),
          const SizedBox(height: 20),
          AppButton(
            label: 'Confirm Demo Alert',
            icon: Icons.sos_rounded,
            variant: AppButtonVariant.emergency,
            onPressed: _startCountdown,
          ),
          const SizedBox(height: 10),
          AppButton(
            label: 'Edit',
            variant: AppButtonVariant.outlined,
            onPressed: () => setState(() => _step = _Step.compose),
          ),
        ],
      ),
    );
  }

  Widget _buildCountdown() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              liveRegion: true,
              label: 'Demo alert in $_remaining seconds',
              child: Container(
                width: 168,
                height: 168,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: AppColors.sosGradient,
                ),
                child: ExcludeSemantics(
                  child: Text(
                    '$_remaining',
                    textScaler: TextScaler.noScaling,
                    style: AppTextStyles.hero.copyWith(
                      fontSize: 72,
                      color: AppColors.textOnPrimary,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Finishing the demo…',
              style: AppTextStyles.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Nothing will be sent. Tap Cancel to stop.',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 28),
            AppButton(
              label: 'Cancel',
              variant: AppButtonVariant.outlined,
              onPressed: _cancelCountdown,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResult() {
    final record = _result!;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(
            child: AppIconBadge(
              icon: Icons.fact_check_outlined,
              size: AppIconBadgeSize.xlarge,
              background: AppColors.warningSoft,
              foreground: AppColors.warning,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Demo complete',
            textAlign: TextAlign.center,
            style: AppTextStyles.headlineMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'No alert was sent',
            textAlign: TextAlign.center,
            style: AppTextStyles.titleMedium.copyWith(
              color: AppColors.sosEmergency,
            ),
          ),
          const SizedBox(height: 16),
          const AppNotice(
            tone: AppCardTone.warning,
            icon: Icons.warning_amber_rounded,
            message:
                'This was a demonstration on this device. Nobody in your '
                'Safe Circle was notified and no emergency service was '
                'contacted. In a real emergency, call your local emergency '
                'number.',
          ),
          const SizedBox(height: 16),
          _buildSummary(),
          const SizedBox(height: 8),
          Text(
            'Recorded on this device · '
            '${formatNotificationTime(record.createdAt)}',
            textAlign: TextAlign.center,
            style: AppTextStyles.bodySmall,
          ),
          const SizedBox(height: 20),
          AppButton(label: 'Done', onPressed: () => context.pop()),
          const SizedBox(height: 10),
          AppButton(
            label: 'Run the demo again',
            variant: AppButtonVariant.outlined,
            onPressed: _restart,
          ),
        ],
      ),
    );
  }
}

class _DemoNotice extends StatelessWidget {
  const _DemoNotice();

  /// Debug builds only. `EYYE24_SOS_API` is compile-time, so any build or
  /// `flutter run` without it (e.g. a plain `flutter run`, which also
  /// reinstalls over a live APK) lands here; this says so instead of
  /// leaving it to guesswork.
  static const debugBuildHint =
      ' This debug build was compiled without EYYE24_SOS_API=true. For the '
      'live SOS flow, rebuild with '
      '--dart-define-from-file=dart_defines/live_sos.json.';

  @override
  Widget build(BuildContext context) {
    return const AppNotice(
      tone: AppCardTone.warning,
      icon: Icons.science_outlined,
      message:
          'Demo mode: SOS alerts are not connected yet. Completing this flow '
          'does not send an alert to anyone.'
          '${kDebugMode ? debugBuildHint : ''}',
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: AppTextStyles.labelSmall),
        const SizedBox(height: 3),
        Text(value, style: AppTextStyles.bodyLarge),
      ],
    );
  }
}
