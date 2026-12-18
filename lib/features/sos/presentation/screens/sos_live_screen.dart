import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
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
import '../../../location/domain/location_access.dart';
import '../../../location/presentation/providers/location_providers.dart';
import '../../data/sos_location_reader.dart';
import '../../data/sos_remote_data_source.dart';
import '../../domain/sos_backend_contract.dart';
import '../../domain/sos_mode.dart';
import '../providers/sos_api_providers.dart';
import '../providers/sos_live_controllers.dart';
import '../widgets/sos_layout.dart';
import 'sos_screen.dart';

const int _countdownSeconds = 3;

/// `/sos`: the real SOS flow in every production build (and in development
/// with `EYYE24_SOS_API`). The local demo ([SosScreen]) only in development
/// builds with demo mode on; otherwise an honest "not available" screen.
/// The demo can never appear in production (see `resolveSosMode`).
class SosRouteScreen extends ConsumerWidget {
  const SosRouteScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(sosApiEnabledProvider)) return const SosLiveScreen();
    if (ref.watch(sosModeProvider) == SosMode.demo) return const SosScreen();
    return const _SosUnavailableScreen();
  }
}

class _SosUnavailableScreen extends StatelessWidget {
  const _SosUnavailableScreen();

  @override
  Widget build(BuildContext context) {
    return const AppScaffold(
      title: 'Emergency SOS',
      body: Padding(
        padding: EdgeInsets.all(24),
        child: AppNotice(
          tone: AppCardTone.warning,
          icon: Icons.info_outline_rounded,
          message:
              'SOS alerts are not available in this build. Nothing can be '
              'sent from here. In a real emergency, call your local '
              'emergency number.',
        ),
      ),
    );
  }
}

enum _Step { compose, review, countdown, sending, sent, failed }

/// Emergency SOS — REAL alert (`POST /families/{id}/sos`).
///
/// The API raises one alert per Safe Circle, so the user picks exactly one
/// (preselected when they have one). It has no category field. The device
/// location is looked for during the countdown (never prompting) and sent
/// if it is ready in time; the alert is never delayed for it. A cancelable
/// countdown guards against an accidental trigger; nothing is sent before
/// it ends, and a failed send is repeated only when the user taps Send
/// Again (after "may have been sent", only after a confirmation).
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

  /// The outcome of the last send, kept here so it survives the send
  /// controller resetting (e.g. when a 401 ends the session).
  SosSendResult? _result;

  /// Re-checks location access when the user returns from system settings.
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: () {
      if (mounted) ref.invalidate(sosLocationAccessProvider);
    },
  );

  @override
  void initState() {
    super.initState();
    _lifecycle; // Start listening.
    // Warm-up: start looking for the location while the user chooses the
    // circle and writes the note, so a fix is usually ready at the send.
    // Never prompts and never delays anything.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(sosSendProvider.notifier).prepareLocation();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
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
    // A second tap before the rebuild must not start a second timer that
    // Cancel would not stop.
    if (_step != _Step.review) return;
    _timer?.cancel();
    setState(() {
      _step = _Step.countdown;
      _remaining = _countdownSeconds;
    });
    // Look for the location while the countdown runs. Never prompts.
    ref.read(sosSendProvider.notifier).prepareLocation();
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
      ..showSnackBar(
        const SnackBar(content: Text('Cancelled. Nothing was sent.')),
      );
  }

  Future<void> _send() => _deliver(
    () => ref
        .read(sosSendProvider.notifier)
        .send(familyId: _familyId!, message: _messageController.text),
  );

  /// Sends again at once. After "may have been sent" the user must confirm
  /// first, because a repeat can alert the Safe Circle twice.
  Future<void> _sendAgain() async {
    if (_step != _Step.failed) return;
    if (_result?.failure?.mayHaveBeenSent ?? false) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Send the alert again?'),
          content: const Text(
            'Your first alert may already have reached your Safe Circle. '
            'Sending again can alert them twice.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Send Again'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted || _step != _Step.failed) return;
    }
    await _deliver(() => ref.read(sosSendProvider.notifier).retry());
  }

  Future<void> _deliver(Future<SosSendResult?> Function() request) async {
    setState(() => _step = _Step.sending);
    final result = await request();
    if (!mounted) return;
    setState(() {
      // Null: no confirmed outcome (e.g. the session changed mid-request).
      // Never shown as sent; worded cautiously, as it may have gone out.
      _result =
          result ??
          const SosSendResult.failed(
            SosSendFailure(SosFailureKind.mayHaveBeenSent),
          );
      _step = _result!.alert != null ? _Step.sent : _Step.failed;
    });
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

  /// A scrolling step body with its actions pinned underneath.
  Widget _withActions({
    required List<Widget> content,
    required List<Widget> actions,
  }) {
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: sosContentPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: content,
            ),
          ),
        ),
        SosBottomActions(children: actions),
      ],
    );
  }

  Widget _buildCompose(List<FamilyGroup> groups) {
    return _withActions(
      content: [
        const SosStepHeader(
          icon: Icons.sos_rounded,
          title: 'Send an emergency alert',
          subtitle:
              'Choose who to alert and add a short note. You review it '
              'before anything is sent.',
        ),
        const SizedBox(height: 16),
        const _LiveNotice(),
        const SizedBox(height: 24),
        Semantics(
          header: true,
          child: Text('Which Safe Circle?', style: AppTextStyles.titleMedium),
        ),
        const SizedBox(height: 4),
        Text(
          'Every other member of the circle you choose is alerted.',
          style: AppTextStyles.bodySmall,
        ),
        const SizedBox(height: 12),
        if (groups.isEmpty)
          const AppNotice(
            tone: AppCardTone.surface,
            icon: Icons.group_off_outlined,
            message:
                'You are not in a Safe Circle yet, so there is nobody to '
                'alert.',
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
                  _CircleOption(group: group, selected: group.id == _familyId),
              ],
            ),
          ),
        if (_familyError)
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 18,
                  color: AppColors.error,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Choose a Safe Circle',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 20),
        TextField(
          controller: _messageController,
          minLines: 3,
          maxLines: 5,
          maxLength: SosRemoteDataSourceImpl.maxMessageLength,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Message (optional)',
            hintText: 'Add a short note for your family',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 8),
        const _LocationNotice(),
      ],
      actions: [
        AppButton(
          label: 'Review Alert',
          variant: AppButtonVariant.emergency,
          onPressed: groups.isEmpty ? null : () => _review(groups),
        ),
      ],
    );
  }

  Widget _buildSummary(List<FamilyGroup> groups) {
    final message = _messageController.text.trim();
    return SosDetailsCard(
      rows: [
        SosDetailRow(
          icon: Icons.groups_outlined,
          label: 'Safe Circle',
          value: _family(groups)?.name ?? 'Safe Circle',
        ),
        SosDetailRow(
          icon: Icons.chat_bubble_outline_rounded,
          label: 'Message',
          value: message.isEmpty ? 'No message' : message,
        ),
      ],
    );
  }

  Widget _buildReview(List<FamilyGroup> groups) {
    return _withActions(
      content: [
        const SosStepHeader(
          icon: Icons.fact_check_outlined,
          title: 'Review your alert',
          subtitle:
              'Every other member of this Safe Circle will be alerted. After '
              'you confirm there is a $_countdownSeconds-second countdown you '
              'can still cancel.',
        ),
        const SizedBox(height: 20),
        _buildSummary(groups),
      ],
      actions: [
        AppButton(
          label: 'Send SOS Alert',
          icon: Icons.sos_rounded,
          variant: AppButtonVariant.emergency,
          onPressed: _startCountdown,
        ),
        AppButton(
          label: 'Edit',
          variant: AppButtonVariant.outlined,
          onPressed: () => setState(() => _step = _Step.compose),
        ),
      ],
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
    final result = _result!;
    final alert = result.alert!;
    return _withActions(
      content: [
        const SizedBox(height: 8),
        const Center(
          child: ExcludeSemantics(
            child: AppIconBadge(
              icon: Icons.check_rounded,
              size: AppIconBadgeSize.xlarge,
              background: AppColors.successSoft,
              foreground: AppColors.success,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            'SOS alert sent',
            textAlign: TextAlign.center,
            style: AppTextStyles.headlineMedium,
          ),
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
        const SizedBox(height: 12),
        SosDetailsCard(
          rows: [
            SosDetailRow(
              icon: result.locationIncluded
                  ? Icons.location_on_outlined
                  : Icons.location_off_outlined,
              label: 'Your location',
              value: result.locationIncluded
                  ? 'Included in the alert'
                  : switch (result.locationMissingReason) {
                      SosLocationMissingReason.permissionOff =>
                        'Not included. Location permission is off for '
                            'EYYE24.',
                      SosLocationMissingReason.serviceOff =>
                        'Not included. Location is turned off on this phone.',
                      _ =>
                        'Not included. Your phone could not find your '
                            'location in time.',
                    },
            ),
          ],
        ),
      ],
      actions: [
        AppButton(
          label: 'View Alert',
          onPressed: () => context.pushReplacement(
            RoutePaths.sosAlertFor(alert.familyId, alert.sosId),
          ),
        ),
        AppButton(
          label: 'Done',
          variant: AppButtonVariant.outlined,
          onPressed: () => context.pop(),
        ),
      ],
    );
  }

  Widget _buildFailed() {
    final failure =
        _result?.failure ??
        const SosSendFailure(SosFailureKind.mayHaveBeenSent);
    final mayHaveBeenSent = failure.mayHaveBeenSent;
    final sessionExpired = failure.kind == SosFailureKind.sessionExpired;
    return _withActions(
      content: [
        const SizedBox(height: 8),
        const Center(
          child: ExcludeSemantics(
            child: AppIconBadge(
              icon: Icons.error_outline_rounded,
              size: AppIconBadgeSize.xlarge,
              background: AppColors.errorSoft,
              foreground: AppColors.error,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            failure.title,
            textAlign: TextAlign.center,
            style: AppTextStyles.headlineMedium,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          failure.message,
          textAlign: TextAlign.center,
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 16),
        AppNotice(
          tone: AppCardTone.warning,
          icon: Icons.warning_amber_rounded,
          message: mayHaveBeenSent
              ? 'Sending again can alert your Safe Circle twice. In a real '
                    'emergency, call your local emergency number.'
              : 'Nobody was alerted. In a real emergency, call your local '
                    'emergency number.',
        ),
      ],
      actions: [
        if (!sessionExpired)
          AppButton(
            label: 'Send Again',
            icon: Icons.sos_rounded,
            variant: AppButtonVariant.emergency,
            onPressed: _sendAgain,
          ),
        if (!sessionExpired)
          AppButton(
            label: 'Edit Alert',
            variant: AppButtonVariant.outlined,
            onPressed: () => setState(() => _step = _Step.compose),
          ),
        AppButton(
          label: 'Close',
          variant: AppButtonVariant.outlined,
          onPressed: () => context.pop(),
        ),
      ],
    );
  }
}

/// Whether the alert can carry the user's location, checked without
/// prompting. Permission is only requested when the user taps the button
/// here, on the compose step, never during the countdown.
class _LocationNotice extends ConsumerWidget {
  const _LocationNotice();

  Future<void> _fix(WidgetRef ref, LocationAccessStatus status) async {
    final service = ref.read(deviceLocationServiceProvider);
    switch (status) {
      case LocationAccessStatus.denied:
        await service.requestAccess();
      case LocationAccessStatus.deniedForever:
        await service.openAppSettings();
      case LocationAccessStatus.serviceDisabled:
        await service.openLocationSettings();
      case LocationAccessStatus.granted:
      case LocationAccessStatus.settingsBlocked:
      case LocationAccessStatus.unavailable:
        return;
    }
    ref.invalidate(sosLocationAccessProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(sosLocationAccessProvider).value;
    if (access == null) return const SizedBox.shrink();
    final status = access.status;
    if (status == LocationAccessStatus.granted) {
      return Row(
        children: [
          const Icon(
            Icons.location_on_outlined,
            size: 18,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Your location is added if your phone finds it in time. The '
              'alert is never delayed for it.',
              style: AppTextStyles.bodySmall,
            ),
          ),
        ],
      );
    }
    final (message, action) = switch (status) {
      LocationAccessStatus.denied => (
        'Location permission is off, so your alert will be sent without '
            'your location.',
        'Allow Location',
      ),
      LocationAccessStatus.deniedForever => (
        'Location is blocked for EYYE24, so your alert will be sent without '
            'your location. You can allow it in Settings.',
        'Open Settings',
      ),
      LocationAccessStatus.serviceDisabled => (
        'Location is turned off on this phone, so your alert will be sent '
            'without your location.',
        'Turn On Location',
      ),
      _ => (
        'Your location may not be available. Your alert will still be '
            'sent.',
        null,
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppNotice(
          tone: AppCardTone.surface,
          icon: Icons.location_off_outlined,
          message: message,
        ),
        if (action != null) ...[
          const SizedBox(height: 8),
          AppButton(
            label: action,
            variant: AppButtonVariant.outlined,
            onPressed: () => _fix(ref, status),
          ),
        ],
      ],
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

/// One selectable Safe Circle. Circles may share a name, so the row also
/// shows what the API returned about each one (type, member count, the
/// user's role) to tell them apart; the selection is always by [group]'s id.
class _CircleOption extends StatelessWidget {
  const _CircleOption({required this.group, required this.selected});

  final FamilyGroup group;
  final bool selected;

  String? get _details {
    final count = group.membersCount;
    final role = group.isOwner == true
        ? 'Owner'
        : (group.myPermission == 'admin' ? 'Admin' : null);
    final parts = [
      ?group.typeLabel,
      if (count != null) count == 1 ? '1 member' : '$count members',
      ?role,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final details = _details;
    final radius = BorderRadius.circular(16);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AnimatedContainer(
        duration: AppConstants.defaultAnimationDuration,
        decoration: BoxDecoration(
          color: selected
              ? AppColors.sosEmergencyBackground
              : AppColors.surface,
          borderRadius: radius,
          border: Border.all(
            color: selected ? AppColors.sosEmergency : AppColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: RadioListTile<String>(
            value: group.id,
            selected: selected,
            activeColor: AppColors.sosEmergency,
            shape: RoundedRectangleBorder(borderRadius: radius),
            contentPadding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
            title: Text(
              group.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.titleMedium,
            ),
            subtitle: details == null
                ? null
                : Text(details, style: AppTextStyles.bodySmall),
          ),
        ),
      ),
    );
  }
}
