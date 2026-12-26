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
import '../../../family/presentation/providers/family_state.dart';
import '../../../location/domain/location_access.dart';
import '../../data/sos_location_reader.dart';
import '../../domain/sos_backend_contract.dart';
import '../../domain/sos_mode.dart';
import '../../domain/sos_targets.dart';
import '../providers/sos_api_providers.dart';
import '../providers/sos_live_controllers.dart';
import '../widgets/sos_layout.dart';
import '../widgets/sos_sharing_card.dart';
import 'sos_screen.dart';

/// Seconds between the Home tap and the send: the only protection against
/// an accidental press, so the SOS needs no second tap.
const int sosCountdownSeconds = 3;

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

enum _Phase {
  preparing,
  loadError,
  noCircle,
  alone,
  countdown,
  sending,
  done,

  /// Cancelled, or a second screen: nothing sent; the screen is closing.
  closed,
}

/// Emergency SOS — ONE TAP (docs/ONE_TAP_SOS_AND_SINGLE_CIRCLE.md).
///
/// The Home tap is the only action needed: this screen starts a
/// [sosCountdownSeconds] countdown at once and then sends a REAL alert
/// (`POST /families/{id}/sos`) to every target circle ([sosTargetsFor]),
/// with [sosDefaultMessage]. Cancel (or Back) during the countdown sends
/// nothing and returns Home. The location is looked for meanwhile (never
/// prompting) and sent only if it is ready; the alert is never delayed for
/// it. A failed circle is sent again only when the user taps Retry.
class SosLiveScreen extends ConsumerStatefulWidget {
  const SosLiveScreen({super.key});

  @override
  ConsumerState<SosLiveScreen> createState() => _SosLiveScreenState();
}

class _SosLiveScreenState extends ConsumerState<SosLiveScreen> {
  final Object _owner = Object();
  late final SosSendController _controller;
  _Phase _phase = _Phase.preparing;
  bool _deciding = false;
  bool _sendStarted = false;
  int _remaining = sosCountdownSeconds;
  Timer? _timer;
  SosTargets? _targets;

  /// The last outcome, kept here so it survives the send controller
  /// resetting (e.g. when a 401 ends the session). Null with [_phase]
  /// done: the outcome is unknown.
  SosSendState? _outcome;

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
    _controller = ref.read(sosSendProvider.notifier);
    if (!_controller.claimScreen(_owner)) {
      // Another SOS screen is already open (e.g. a double tap on Home):
      // this one sends nothing and removes ITS OWN route (it may lie
      // under the other one, so a plain pop could close the wrong screen).
      _phase = _Phase.closed;
      _sendStarted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) {
          Navigator.of(context).removeRoute(route);
        }
      });
      return;
    }
    // Start looking for the location now, so a fix is usually ready when
    // the countdown ends. Never prompts and never delays anything.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.prepareLocation();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    _controller.releaseScreen(_owner);
    super.dispose();
  }

  /// Once the circle list is known: decide whether there is anyone to
  /// alert, then start the countdown.
  void _decide(FamilyState family) {
    if (_deciding || _phase != _Phase.preparing) return;
    _deciding = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _deciding = false;
      if (!mounted || _phase != _Phase.preparing) return;
      if (family.listStatus == FamilyListStatus.error && !family.hasGroup) {
        setState(() => _phase = _Phase.loadError);
        return;
      }
      final targets = sosTargetsFor(family.groups);
      setState(() {
        _targets = targets;
        if (targets.hasNoCircle) {
          _phase = _Phase.noCircle;
        } else if (targets.send.isEmpty) {
          _phase = _Phase.alone;
        } else {
          _startCountdown();
        }
      });
    });
  }

  void _startCountdown() {
    _phase = _Phase.countdown;
    _remaining = sosCountdownSeconds;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _phase != _Phase.countdown) {
        timer.cancel();
        return;
      }
      if (_remaining > 1) {
        setState(() => _remaining--);
        return;
      }
      timer.cancel();
      _send();
    });
  }

  /// Cancel or Back during the countdown: nothing is sent; back to Home.
  void _cancel() {
    if (_phase != _Phase.countdown || _sendStarted) return;
    _timer?.cancel();
    setState(() => _phase = _Phase.closed);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Cancelled. Nothing was sent.')),
      );
    _leave();
  }

  /// Back to where the SOS was opened from; Home if it was the first screen
  /// (e.g. opened from a link).
  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RoutePaths.home);
    }
  }

  Future<void> _send() async {
    // One tap = one SOS per circle: the countdown ends only once.
    if (_sendStarted) return;
    _sendStarted = true;
    await _deliver(() => _controller.sendToCircles(_targets!.send));
  }

  /// Sends again to the circles that failed. After "may have been sent" the
  /// user must confirm first, because a repeat can alert a circle twice.
  Future<void> _retry() async {
    final outcome = _outcome;
    if (_phase != _Phase.done || outcome == null) return;
    if (outcome.failed.any((r) => r.result.failure!.mayHaveBeenSent)) {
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
      if (confirmed != true || !mounted || _phase != _Phase.done) return;
    }
    await _deliver(_controller.retryFailed);
  }

  Future<void> _deliver(Future<SosSendState?> Function() request) async {
    setState(() => _phase = _Phase.sending);
    final result = await request();
    if (!mounted) return;
    setState(() {
      // Null: no confirmed outcome (e.g. the session changed mid-request).
      // Never shown as sent; worded cautiously, as it may have gone out.
      _outcome = result;
      _phase = _Phase.done;
    });
  }

  @override
  Widget build(BuildContext context) {
    final family = ref.watch(familyProvider);
    // Keeps the auto-disposed send state alive while this screen is open.
    ref.watch(sosSendProvider);
    if (_phase == _Phase.preparing && !family.isListLoading) _decide(family);
    final blocksBack = _phase == _Phase.countdown || _phase == _Phase.sending;
    return PopScope(
      canPop: !blocksBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _phase == _Phase.countdown) _cancel();
        // While sending, Back waits for the result.
      },
      child: AppScaffold(
        title: 'Emergency SOS',
        body: switch (_phase) {
          _Phase.preparing => _buildPreparing(),
          _Phase.loadError => _buildLoadError(),
          _Phase.noCircle => _buildNoCircle(),
          _Phase.alone => _buildAlone(),
          _Phase.countdown => _buildCountdown(),
          _Phase.sending => _buildSending(),
          _Phase.done => _buildDone(),
          _Phase.closed => const Center(child: Text('Nothing was sent.')),
        },
      ),
    );
  }

  /// A body with its actions at the bottom. When the screen is too short
  /// (small phone, large text) the actions scroll with the content
  /// instead of squeezing it.
  Widget _withActions({
    required List<Widget> content,
    required List<Widget> actions,
  }) {
    return CustomScrollView(
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: sosContentPadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: content,
                ),
              ),
              const Spacer(),
              SosBottomActions(children: actions),
            ],
          ),
        ),
      ],
    );
  }

  Widget _statusIcon(IconData icon, {required bool ok}) => Center(
    child: ExcludeSemantics(
      child: AppIconBadge(
        icon: icon,
        size: AppIconBadgeSize.xlarge,
        background: ok ? AppColors.successSoft : AppColors.errorSoft,
        foreground: ok ? AppColors.success : AppColors.error,
      ),
    ),
  );

  Widget _heading(String text) => Semantics(
    header: true,
    liveRegion: true,
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: AppTextStyles.headlineMedium,
    ),
  );

  Widget _body(String text) => Text(
    text,
    textAlign: TextAlign.center,
    style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary),
  );

  static const _emergencyNumberNote = AppNotice(
    tone: AppCardTone.warning,
    icon: Icons.warning_amber_rounded,
    message:
        'Nobody was alerted. In a real emergency, call your local emergency '
        'number.',
  );

  Widget _buildPreparing() {
    return _withActions(
      content: const [
        SizedBox(height: 48),
        Center(child: CircularProgressIndicator()),
        SizedBox(height: 16),
        Text('Getting your Safe Circle…', textAlign: TextAlign.center),
      ],
      actions: [
        AppButton(
          label: 'Cancel',
          variant: AppButtonVariant.outlined,
          onPressed: _leave,
        ),
      ],
    );
  }

  Widget _buildLoadError() {
    return _withActions(
      content: [
        const SizedBox(height: 8),
        _statusIcon(Icons.error_outline_rounded, ok: false),
        const SizedBox(height: 16),
        _heading('Your alert was not sent'),
        const SizedBox(height: 12),
        _body(
          'EYYE24 could not load your Safe Circle, so it does not know who '
          'to alert. Check your connection and try again.',
        ),
        const SizedBox(height: 16),
        _emergencyNumberNote,
      ],
      actions: [
        AppButton(
          label: 'Try Again',
          variant: AppButtonVariant.emergency,
          onPressed: () {
            setState(() => _phase = _Phase.preparing);
            ref.read(familyProvider.notifier).loadFamilies();
          },
        ),
        AppButton(
          label: 'Close',
          variant: AppButtonVariant.outlined,
          onPressed: _leave,
        ),
      ],
    );
  }

  Widget _buildNoCircle() {
    return _withActions(
      content: [
        const SizedBox(height: 8),
        const Center(
          child: ExcludeSemantics(
            child: AppIconBadge(
              icon: Icons.group_add_outlined,
              size: AppIconBadgeSize.xlarge,
              background: AppColors.sosEmergencyBackground,
              foreground: AppColors.sosEmergency,
            ),
          ),
        ),
        const SizedBox(height: 16),
        _heading('Create your Safe Circle first'),
        const SizedBox(height: 12),
        _body(
          'An SOS alerts the members of your Safe Circle. You are not in one '
          'yet, so there is nobody to alert.',
        ),
        const SizedBox(height: 16),
        _emergencyNumberNote,
      ],
      actions: [
        AppButton(
          key: const ValueKey('sos-create-circle'),
          label: 'Create Safe Circle',
          onPressed: () => context.pushReplacement(RoutePaths.familyCreate),
        ),
        AppButton(
          label: 'Close',
          variant: AppButtonVariant.outlined,
          onPressed: _leave,
        ),
      ],
    );
  }

  Widget _buildAlone() {
    final circle = _ownedFirst(_targets!.alone);
    return _withActions(
      content: [
        const SizedBox(height: 8),
        const Center(
          child: ExcludeSemantics(
            child: AppIconBadge(
              icon: Icons.person_add_alt_1_outlined,
              size: AppIconBadgeSize.xlarge,
              background: AppColors.sosEmergencyBackground,
              foreground: AppColors.sosEmergency,
            ),
          ),
        ),
        const SizedBox(height: 16),
        _heading('Add a family member first so someone can receive your alert'),
        const SizedBox(height: 12),
        _body(
          'You are the only member of your Safe Circle, so an alert would '
          'reach nobody.',
        ),
        const SizedBox(height: 16),
        _emergencyNumberNote,
      ],
      actions: [
        AppButton(
          key: const ValueKey('sos-invite-member'),
          label: 'Invite a Family Member',
          onPressed: () => context.pushReplacement(
            RoutePaths.familyInvite,
            extra: circle.id,
          ),
        ),
        AppButton(
          label: 'Close',
          variant: AppButtonVariant.outlined,
          onPressed: _leave,
        ),
      ],
    );
  }

  static FamilyGroup _ownedFirst(List<FamilyGroup> circles) =>
      circles.where((c) => c.isOwner == true).firstOrNull ?? circles.first;

  Widget _buildCountdown() {
    final count = _targets?.send.length ?? 1;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              liveRegion: true,
              label: 'Sending SOS alert in $_remaining seconds',
              child: Center(
                child: Container(
                  width: 184,
                  height: 184,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: AppColors.sosGradient,
                  ),
                  child: ExcludeSemantics(
                    child: Text(
                      '$_remaining',
                      key: const ValueKey('sos-countdown'),
                      textScaler: TextScaler.noScaling,
                      style: AppTextStyles.hero.copyWith(
                        fontSize: 80,
                        color: AppColors.textOnPrimary,
                      ),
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
            const SizedBox(height: 8),
            Text(
              count > 1
                  ? 'Your $count Safe Circles will be alerted. This does not '
                        'contact emergency services.'
                  : 'Your Safe Circle will be alerted. This does not contact '
                        'emergency services.',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 32),
            SizedBox(
              height: 64,
              child: AppButton(
                key: const ValueKey('sos-cancel'),
                label: 'Cancel',
                icon: Icons.close_rounded,
                variant: AppButtonVariant.outlined,
                onPressed: _cancel,
              ),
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

  Widget _buildDone() {
    final outcome = _outcome;
    if (outcome == null || outcome.results.isEmpty) {
      // No confirmed outcome: never shown as sent.
      return _buildFailed(
        const SosSendFailure(SosFailureKind.mayHaveBeenSent),
        canRetry: false,
      );
    }
    final sent = outcome.sent;
    final failed = outcome.failed;
    if (sent.isEmpty) {
      final failure = failed.first.result.failure!;
      final sessionExpired = failed.any(
        (r) => r.result.failure!.kind == SosFailureKind.sessionExpired,
      );
      return _buildFailed(failure, canRetry: !sessionExpired);
    }
    return _buildSent(outcome);
  }

  Widget _buildSent(SosSendState outcome) {
    final sent = outcome.sent;
    final failed = outcome.failed;
    final total = outcome.results.length;
    final partial = failed.isNotEmpty;
    final skipped = _targets?.alone ?? const <FamilyGroup>[];
    final multi = total > 1;
    return _withActions(
      content: [
        const SizedBox(height: 8),
        _statusIcon(
          partial ? Icons.warning_amber_rounded : Icons.check_rounded,
          ok: !partial,
        ),
        const SizedBox(height: 16),
        _heading(
          partial
              ? 'Sent to ${sent.length} of $total Safe Circles'
              : 'SOS alert sent',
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
        if (multi || partial) ...[
          const SizedBox(height: 16),
          _CircleResults(results: outcome.results, onView: _viewAlert),
        ],
        if (skipped.isNotEmpty) ...[
          const SizedBox(height: 12),
          AppNotice(
            tone: AppCardTone.surface,
            icon: Icons.group_off_outlined,
            message:
                'Not sent to ${skipped.map((c) => c.name).join(', ')}: '
                'nobody else is in ${skipped.length == 1 ? 'it' : 'them'} yet.',
          ),
        ],
        SosSentSharingNotice(
          alerts: [
            for (final r in sent)
              (
                familyId: r.result.alert!.familyId,
                sosId: r.result.alert!.sosId,
              ),
          ],
        ),
        const SizedBox(height: 12),
        _LocationResult(sent: sent),
      ],
      actions: [
        if (partial)
          AppButton(
            key: const ValueKey('sos-retry-failed'),
            label: failed.length == 1
                ? 'Retry ${failed.single.circleName ?? 'Failed Circle'}'
                : 'Retry ${failed.length} Failed Circles',
            icon: Icons.refresh_rounded,
            variant: AppButtonVariant.emergency,
            onPressed: _retry,
          ),
        if (!multi)
          AppButton(
            label: 'View Alert',
            onPressed: () => _viewAlert(sent.single),
          ),
        AppButton(
          label: 'Done',
          variant: AppButtonVariant.outlined,
          onPressed: _leave,
        ),
      ],
    );
  }

  void _viewAlert(SosCircleResult result) {
    final alert = result.result.alert!;
    context.pushReplacement(
      RoutePaths.sosAlertFor(alert.familyId, alert.sosId),
    );
  }

  Widget _buildFailed(SosSendFailure failure, {required bool canRetry}) {
    final mayHaveBeenSent = failure.mayHaveBeenSent;
    final retryable = canRetry && (_outcome?.failed.isNotEmpty ?? false);
    return _withActions(
      content: [
        const SizedBox(height: 8),
        _statusIcon(Icons.error_outline_rounded, ok: false),
        const SizedBox(height: 16),
        _heading(failure.title),
        const SizedBox(height: 12),
        _body(failure.message),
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
        if (retryable)
          AppButton(
            label: 'Send Again',
            icon: Icons.sos_rounded,
            variant: AppButtonVariant.emergency,
            onPressed: _retry,
          ),
        AppButton(
          label: 'Close',
          variant: AppButtonVariant.outlined,
          onPressed: _leave,
        ),
      ],
    );
  }
}

/// Per-circle outcome when the SOS went to more than one circle, or some
/// failed: never hides a partial failure.
class _CircleResults extends StatelessWidget {
  const _CircleResults({required this.results, required this.onView});

  final List<SosCircleResult> results;
  final void Function(SosCircleResult) onView;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        children: [
          for (final r in results)
            Padding(
              key: ValueKey('sos-circle-result-${r.familyId}'),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Icon(
                    r.result.isSent
                        ? Icons.check_circle_rounded
                        : Icons.error_rounded,
                    color: r.result.isSent
                        ? AppColors.success
                        : AppColors.error,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.circleName ?? 'Safe Circle',
                          style: AppTextStyles.titleMedium,
                        ),
                        Text(
                          r.result.isSent
                              ? 'Alert sent'
                              : r.result.failure!.title,
                          style: AppTextStyles.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (r.result.isSent)
                    TextButton(
                      onPressed: () => onView(r),
                      child: const Text('View'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Whether the sent alert carried the location, and — when it did not
/// because location is off — a small way to allow it, so the active SOS can
/// share where the sender is now. Only after the send; nothing ever prompts
/// before it.
class _LocationResult extends ConsumerStatefulWidget {
  const _LocationResult({required this.sent});

  final List<SosCircleResult> sent;

  @override
  ConsumerState<_LocationResult> createState() => _LocationResultState();
}

class _LocationResultState extends ConsumerState<_LocationResult> {
  /// See [SosSharingCard]: only the prompt itself says "never".
  bool _promptBlocked = false;

  Future<void> _fix(LocationAccessStatus status) async {
    final access = await fixSosLocation(ref, status);
    if (!mounted) return;
    if (access != null) {
      setState(
        () =>
            _promptBlocked = access.status == LocationAccessStatus.deniedForever,
      );
    }
    ref.invalidate(sosLocationAccessProvider);
  }

  @override
  Widget build(BuildContext context) {
    final sent = widget.sent;
    final withLocation = sent.where((r) => r.result.locationIncluded).length;
    final reason = sent
        .map((r) => r.result.locationMissingReason)
        .nonNulls
        .firstOrNull;
    final String value;
    if (withLocation == sent.length) {
      value = 'Location included';
    } else if (withLocation > 0) {
      value = 'Location included in some of the alerts';
    } else {
      value = switch (reason) {
        SosLocationMissingReason.permissionOff =>
          'Sent without your location. Location permission is off for '
              'EYYE24.',
        SosLocationMissingReason.serviceOff =>
          'Sent without your location. Location is turned off on this '
              'phone.',
        _ =>
          'Sent without your location. Your phone could not find it in '
              'time.',
      };
    }
    final reported = ref.watch(sosLocationAccessProvider).value?.status;
    final access = reported == LocationAccessStatus.denied && _promptBlocked
        ? LocationAccessStatus.deniedForever
        : reported;
    final action = withLocation == sent.length
        ? null
        : sosLocationFixLabel(access);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SosDetailsCard(
          rows: [
            SosDetailRow(
              icon: withLocation > 0
                  ? Icons.location_on_outlined
                  : Icons.location_off_outlined,
              label: 'Your location',
              value: value,
            ),
          ],
        ),
        if (action != null) ...[
          const SizedBox(height: 8),
          Text(
            sent.length == 1
                ? 'Allow location so your Safe Circle can see where you are '
                      'now.'
                : 'Allow location so your Safe Circles can see where you '
                      'are now.',
            style: AppTextStyles.bodySmall,
          ),
          const SizedBox(height: 8),
          AppButton(
            key: const ValueKey('sos-allow-location'),
            label: action,
            variant: AppButtonVariant.outlined,
            onPressed: () => _fix(access!),
          ),
        ],
      ],
    );
  }
}
