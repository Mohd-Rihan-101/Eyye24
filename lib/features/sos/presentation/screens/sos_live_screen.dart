import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../family/domain/family_group.dart';
import '../../../family/presentation/providers/family_controller.dart';
import '../../data/sos_remote_data_source.dart';
import '../providers/sos_api_providers.dart';
import '../providers/sos_live_controllers.dart';
import 'sos_screen.dart';

const int _countdownSeconds = 3;

/// `/sos`: the real SOS flow when `EYYE24_SOS_API` is on, otherwise the
/// local demo ([SosScreen]) exactly as before.
class SosRouteScreen extends ConsumerWidget {
  const SosRouteScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(sosApiEnabledProvider) ? const SosLiveScreen() : const SosScreen();
}

enum _Step { compose, review, countdown, sending, sent, failed }

/// Emergency SOS — REAL alert (`POST /families/{id}/sos`).
///
/// The API raises one alert per Safe Circle, so the user picks exactly one
/// (preselected when they have one). It has no category or location field
/// and the app has no location source yet, so neither is sent. A
/// cancelable countdown guards against an accidental trigger; nothing is
/// sent before it ends, and a failed send is never repeated automatically.
class SosLiveScreen extends ConsumerStatefulWidget {
  const SosLiveScreen({super.key});

  @override
  ConsumerState<SosLiveScreen> createState() => _SosLiveScreenState();
}

class _SosLiveScreenState extends ConsumerState<SosLiveScreen> {
  final _messageController = TextEditingController();
  _Step _step = _Step.compose;
  String? _familyId;
  bool _familyError = false;
  int _remaining = _countdownSeconds;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _messageController.dispose();
    super.dispose();
  }

  FamilyGroup? _family(List<FamilyGroup> groups) =>
      groups.where((group) => group.id == _familyId).firstOrNull;

  void _review(List<FamilyGroup> groups) {
    if (_family(groups) == null) {
      setState(() => _familyError = true);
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
      _send();
    });
  }

  void _cancelCountdown() {
    _timer?.cancel();
    setState(() => _step = _Step.review);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Cancelled. Nothing was sent.')));
  }

  Future<void> _send() async {
    setState(() => _step = _Step.sending);
    final alert = await ref
        .read(sosSendProvider.notifier)
        .send(familyId: _familyId!, message: _messageController.text);
    if (!mounted) return;
    setState(() => _step = alert != null ? _Step.sent : _Step.failed);
  }

  void _handleBack() {
    switch (_step) {
      case _Step.review:
      case _Step.failed:
        setState(() => _step = _Step.compose);
      case _Step.countdown:
        _cancelCountdown();
      case _Step.sending:
        break; // The request is in flight; wait for its result.
      case _Step.compose:
      case _Step.sent:
        context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(familyProvider).groups;
    // Keeps the auto-disposed send state alive while a request is in flight.
    ref.watch(sosSendProvider);
    // One Safe Circle: nothing to choose.
    if (_familyId == null && groups.length == 1) _familyId = groups.single.id;
    final leavesScreen = _step == _Step.compose || _step == _Step.sent;
    return PopScope(
      canPop: leavesScreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: AppScaffold(
        title: 'Emergency SOS',
        body: switch (_step) {
          _Step.compose => _buildCompose(groups),
          _Step.review => _buildReview(groups),
          _Step.countdown => _buildCountdown(),
          _Step.sending => _buildSending(),
          _Step.sent => _buildSent(groups),
          _Step.failed => _buildFailed(),
        },
      ),
    );
  }

  Widget _buildCompose(List<FamilyGroup> groups) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _LiveNotice(),
          const SizedBox(height: 20),
          Text('Which Safe Circle?', style: AppTextStyles.titleMedium),
          const SizedBox(height: 4),
          if (groups.isEmpty)
            Text(
              'You are not in a Safe Circle yet, so there is nobody to alert.',
              style: AppTextStyles.bodySmall,
            )
          else
            RadioGroup<String>(
              groupValue: _familyId,
              onChanged: (value) => setState(() {
                _familyId = value;
                _familyError = false;
              }),
              child: Column(
                children: [
                  for (final group in groups)
                    RadioListTile<String>(
                      value: group.id,
                      title: Text(group.name, style: AppTextStyles.bodyLarge),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                    ),
                ],
              ),
            ),
          if (_familyError) ...[
            const SizedBox(height: 4),
            Text(
              'Choose a Safe Circle',
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.error),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _messageController,
            minLines: 2,
            maxLines: 4,
            maxLength: SosRemoteDataSourceImpl.maxMessageLength,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Message (optional)',
              hintText: 'Add a short note for your family',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 20),
          AppButton(
            label: 'Review Alert',
            variant: AppButtonVariant.emergency,
            onPressed: groups.isEmpty ? null : () => _review(groups),
          ),
        ],
      ),
    );
  }

  Widget _buildSummary(List<FamilyGroup> groups) {
    final message = _messageController.text.trim();
    return AppCard(
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SummaryRow(
            label: 'Safe Circle',
            value: _family(groups)?.name ?? 'Safe Circle',
          ),
          const SizedBox(height: 12),
          _SummaryRow(
            label: 'Message',
            value: message.isEmpty ? 'No message' : message,
          ),
        ],
      ),
    );
  }

  Widget _buildReview(List<FamilyGroup> groups) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Review your alert', style: AppTextStyles.headlineMedium),
          const SizedBox(height: 6),
          Text(
            'Every other member of this Safe Circle will be alerted. After '
            'you confirm there is a $_countdownSeconds-second countdown you '
            'can still cancel.',
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          _buildSummary(groups),
          const SizedBox(height: 20),
          AppButton(
            label: 'Send SOS Alert',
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
              label: 'Sending SOS alert in $_remaining seconds',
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
              'Sending your SOS alert…',
              style: AppTextStyles.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Tap Cancel to stop. Nothing is sent before the countdown ends.',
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

  Widget _buildSending() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Sending…'),
        ],
      ),
    );
  }

  Widget _buildSent(List<FamilyGroup> groups) {
    final alert = ref.watch(sosSendProvider).alert!;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(
            child: AppIconBadge(
              icon: Icons.check_rounded,
              size: AppIconBadgeSize.xlarge,
              background: AppColors.successSoft,
              foreground: AppColors.success,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'SOS alert sent',
            textAlign: TextAlign.center,
            style: AppTextStyles.headlineMedium,
          ),
          const SizedBox(height: 16),
          const AppNotice(
            tone: AppCardTone.warning,
            icon: Icons.info_outline_rounded,
            message:
                'The server accepted your alert and is notifying your Safe '
                'Circle. Delivery to their phones is not guaranteed. In a '
                'real emergency, also call your local emergency number.',
          ),
          const SizedBox(height: 16),
          _buildSummary(groups),
          const SizedBox(height: 20),
          AppButton(
            label: 'View Alert',
            onPressed: () => context.pushReplacement(
              RoutePaths.sosAlertFor(alert.familyId, alert.sosId),
            ),
          ),
          const SizedBox(height: 10),
          AppButton(
            label: 'Done',
            variant: AppButtonVariant.outlined,
            onPressed: () => context.pop(),
          ),
        ],
      ),
    );
  }

  Widget _buildFailed() {
    final send = ref.watch(sosSendProvider);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(
            child: AppIconBadge(
              icon: Icons.error_outline_rounded,
              size: AppIconBadgeSize.xlarge,
              background: AppColors.errorSoft,
              foreground: AppColors.error,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            send.mayHaveBeenSent
                ? 'Your alert may not have been sent'
                : 'Your alert was not sent',
            textAlign: TextAlign.center,
            style: AppTextStyles.headlineMedium,
          ),
          const SizedBox(height: 12),
          Text(
            send.error ?? 'Could not send the SOS alert.',
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyMedium,
          ),
          const SizedBox(height: 16),
          AppNotice(
            tone: AppCardTone.warning,
            icon: Icons.warning_amber_rounded,
            message: send.mayHaveBeenSent
                ? 'The server may still have received it. Sending again can '
                      'alert your Safe Circle twice. In a real emergency, call '
                      'your local emergency number.'
                : 'Nobody was alerted. In a real emergency, call your local '
                      'emergency number.',
          ),
          const SizedBox(height: 20),
          AppButton(
            label: 'Try Again',
            variant: AppButtonVariant.emergency,
            onPressed: () => setState(() => _step = _Step.review),
          ),
          const SizedBox(height: 10),
          AppButton(
            label: 'Close',
            variant: AppButtonVariant.outlined,
            onPressed: () => context.pop(),
          ),
        ],
      ),
    );
  }
}

class _LiveNotice extends StatelessWidget {
  const _LiveNotice();

  @override
  Widget build(BuildContext context) {
    return const AppNotice(
      tone: AppCardTone.warning,
      icon: Icons.sos_rounded,
      message:
          'This sends a REAL alert to every other member of the Safe Circle '
          'you choose. It does not contact emergency services.',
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
