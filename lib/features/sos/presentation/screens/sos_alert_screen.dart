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
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../family/domain/family_group.dart';
import '../../../family/presentation/providers/family_controller.dart';
import '../../../notifications/presentation/utils/notification_time.dart';
import '../../data/sos_remote_data_source.dart';
import '../../domain/sos_alert.dart';
import '../providers/sos_live_controllers.dart';
import '../providers/sos_live_location_controller.dart';
import '../providers/sos_location_upload_controller.dart';
import '../widgets/sos_layout.dart';
import '../widgets/sos_live_location_section.dart';
import '../widgets/sos_responses_section.dart';
import '../widgets/sos_sharing_card.dart';

/// How often the sender's location is re-fetched while the alert is active,
/// this screen is visible and the app is in the foreground.
const sosLocationRefreshInterval = Duration(seconds: 20);

/// One real SOS alert: `GET /families/{id}/sos/{sos}`, plus Acknowledge
/// (other members) and Resolve.
///
/// Everything shown comes from the server. Who may resolve is decided by
/// the server (the member who raised it, the owner or an admin); the
/// button is only offered where that looks possible, and a `403` is shown
/// as returned. Also opened by a tapped SOS push or Notification Center
/// card that carries valid `family_id` / `sos_id`
/// (`resolveNotificationDestination`).
///
/// While the alert is active it also shows where the sender is
/// ([sosLiveLocationProvider]), refreshed like Lost Phone's Track screen:
/// only in the foreground and while visible, at once on return, and never
/// after the alert is resolved or the screen is closed.
///
/// The sender also sees who has acknowledged, reloaded every
/// [SosAlertController.pollInterval] by the controller. The same lifecycle
/// listener pauses it in the background and reloads it on return.
class SosAlertScreen extends ConsumerStatefulWidget {
  const SosAlertScreen({
    super.key,
    required this.familyId,
    required this.sosId,
  });

  final String familyId;
  final String sosId;

  @override
  ConsumerState<SosAlertScreen> createState() => _SosAlertScreenState();
}

class _SosAlertScreenState extends ConsumerState<SosAlertScreen> {
  late final Timer _timer;
  late final AppLifecycleListener _lifecycle;
  late ProviderSubscription<bool> _active;
  bool _foreground = true;
  bool _visible = true;

  SosAlertKey get _key => (familyId: widget.familyId, sosId: widget.sosId);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        final foreground = state == AppLifecycleState.resumed;
        ref.read(sosAlertProvider(_key).notifier).setAppActive(foreground);
        if (foreground && !_foreground && _visible) _refreshLocation();
        _foreground = foreground;
      },
    );
    _timer = Timer.periodic(sosLocationRefreshInterval, (_) {
      if (_foreground && _visible) _refreshLocation();
    });
    _active = _listenActive();
  }

  @override
  void didUpdateWidget(SosAlertScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.familyId == widget.familyId &&
        oldWidget.sosId == widget.sosId) {
      return;
    }
    _active.close();
    _active = _listenActive();
  }

  @override
  void dispose() {
    _active.close();
    _timer.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  /// The first location load, as soon as the alert is known to be active.
  ProviderSubscription<bool> _listenActive() => ref.listenManual(
    sosAlertProvider(_key).select((s) => s.alert?.isActive ?? false),
    (_, active) {
      if (!active) return;
      Future.microtask(() {
        _refreshLocation();
        // Opening the sender's own alert starts a new sharing window if the
        // last one ended. Does nothing for any other alert.
        if (mounted) {
          ref.read(sosLocationUploadProvider.notifier).alertOpened(_key);
        }
      });
    },
    fireImmediately: true,
  );

  /// Does nothing unless the alert is active.
  void _refreshLocation() {
    if (!mounted) return;
    unawaited(ref.read(sosLiveLocationProvider(_key).notifier).refresh());
  }

  /// Pull to refresh: the alert, then (if still active) the location.
  Future<void> _refreshAll() async {
    await ref.read(sosAlertProvider(_key).notifier).load();
    if (!mounted) return;
    await ref.read(sosLiveLocationProvider(_key).notifier).refresh();
  }

  @override
  Widget build(BuildContext context) {
    // Covered by another route: pause; shown again: refresh at once.
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) Future.microtask(_refreshLocation);
    _visible = visible;

    final state = ref.watch(sosAlertProvider(_key));
    // Watched here, not in the scrolling list, so the last known position
    // is kept for as long as this screen is open.
    final live = ref.watch(sosLiveLocationProvider(_key));
    final controller = ref.read(sosAlertProvider(_key).notifier);
    final alert = state.alert;

    final Widget body;
    if (alert == null && state.isLoading) {
      body = const _Loading();
    } else if (alert == null) {
      body = _LoadError(
        message: state.loadError ?? 'Could not load this SOS alert.',
        onRetry: controller.load,
      );
    } else {
      body = _AlertDetails(
        alert: alert,
        state: state,
        controller: controller,
        live: live,
        onRefresh: _refreshAll,
        onRetryLocation: _refreshLocation,
      );
    }
    // Back is always allowed and lands on Home, where an unresolved own SOS
    // stays as a banner. Normally Home is underneath; if this screen is the
    // only page (opened directly), Back goes Home instead of closing the
    // app.
    return PopScope(
      canPop: context.canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go(RoutePaths.home);
      },
      child: AppScaffold(title: 'SOS Alert', body: body),
    );
  }
}

class _AlertDetails extends ConsumerWidget {
  const _AlertDetails({
    required this.alert,
    required this.state,
    required this.controller,
    required this.live,
    required this.onRefresh,
    required this.onRetryLocation,
  });

  final SosAlert alert;
  final SosAlertState state;
  final SosAlertController controller;
  final SosLiveLocationState live;
  final Future<void> Function() onRefresh;
  final VoidCallback onRetryLocation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
    final family = ref
        .watch(familyProvider)
        .groups
        .where((group) => group.id == alert.familyId)
        .firstOrNull;
    final raisedByMe = userId != null && '$userId' == alert.triggeredBy;
    final canResolve =
        alert.isActive &&
        (raisedByMe ||
            family?.isOwner == true ||
            family?.myPermission == 'admin');
    final canAcknowledge = alert.isActive && !raisedByMe;
    final showAcknowledge = canAcknowledge && !state.acknowledged;
    final triggeredAt = alert.triggeredAt;
    final resolvedAt = alert.resolvedAt;

    final actions = [
      if (showAcknowledge)
        AppButton(
          label: 'Acknowledge',
          icon: Icons.front_hand_outlined,
          variant: AppButtonVariant.emergency,
          isLoading: state.busy == SosAlertAction.acknowledge,
          onPressed: state.busy == null ? controller.acknowledge : null,
        ),
      if (canResolve)
        AppButton(
          label: raisedByMe ? "I'm Safe — Resolve" : 'Mark as Resolved',
          variant: AppButtonVariant.outlined,
          isLoading: state.busy == SosAlertAction.resolve,
          onPressed: state.busy == null ? () => _resolve(context) : null,
        ),
    ];

    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: onRefresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: sosContentPadding,
              children: [
                _StatusBanner(
                  active: alert.isActive,
                  raisedByMe: raisedByMe,
                  acknowledged: state.acknowledged,
                ),
                // Who has acknowledged: only for the member who raised it.
                if (raisedByMe) ...[
                  const SizedBox(height: 12),
                  SosResponsesSection(
                    alert: alert,
                    isRefreshing: state.isRefreshing,
                    hasError: state.responsesError,
                    onRetry: controller.refresh,
                    myUserId: '$userId',
                  ),
                ],
                if (state.actionError != null) ...[
                  const SizedBox(height: 12),
                  Semantics(
                    liveRegion: true,
                    child: AppNotice(
                      tone: AppCardTone.warning,
                      icon: Icons.error_outline_rounded,
                      message: state.actionError!,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                if (alert.isActive && raisedByMe)
                  SosSharingCard(alert: alert, circleName: family?.name),
                SosLiveLocationSection(
                  alert: alert,
                  live: live,
                  // Only while help is needed, and never to the user's own
                  // SOS.
                  showDirections: alert.isActive && !raisedByMe,
                  onRetry: onRetryLocation,
                ),
                SosDetailsCard(
                  rows: [
                    SosDetailRow(
                      icon: Icons.groups_outlined,
                      label: 'Safe Circle',
                      value: _familyName(family),
                    ),
                    SosDetailRow(
                      icon: Icons.person_outline_rounded,
                      label: 'Raised by',
                      value: raisedByMe
                          ? 'You'
                          : 'A member of this Safe Circle',
                    ),
                    if (triggeredAt != null)
                      SosDetailRow(
                        icon: Icons.schedule_rounded,
                        label: 'Raised',
                        value: formatNotificationTime(triggeredAt.toLocal()),
                      ),
                    SosDetailRow(
                      icon: Icons.chat_bubble_outline_rounded,
                      label: 'Message',
                      value: alert.message ?? 'No message',
                    ),
                    SosDetailRow(
                      icon: Icons.location_on_outlined,
                      label: 'Location when raised',
                      value: alert.hasLocation
                          ? '${alert.latitude!.toStringAsFixed(5)}, '
                                '${alert.longitude!.toStringAsFixed(5)}'
                          : 'Not shared',
                    ),
                    if (resolvedAt != null)
                      SosDetailRow(
                        icon: Icons.task_alt_rounded,
                        label: 'Resolved',
                        value: formatNotificationTime(resolvedAt.toLocal()),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (actions.isNotEmpty)
          SosBottomActions(
            note: showAcknowledge
                ? 'Acknowledging tells your Safe Circle you have seen this '
                      'alert. It stays active until it is resolved.'
                : null,
            children: actions,
          ),
      ],
    );
  }

  String _familyName(FamilyGroup? family) => family?.name ?? 'Safe Circle';

  Future<void> _resolve(BuildContext context) async {
    final note = await showDialog<String>(
      context: context,
      builder: (context) => const _ResolveDialog(),
    );
    if (note == null) return; // Cancelled.
    await controller.resolve(note: note.trim().isEmpty ? null : note);
  }
}

class _ResolveDialog extends StatefulWidget {
  const _ResolveDialog();

  @override
  State<_ResolveDialog> createState() => _ResolveDialogState();
}

class _ResolveDialogState extends State<_ResolveDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Resolve this SOS?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your Safe Circle will see that this alert is resolved.',
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _note,
              maxLength: SosRemoteDataSourceImpl.maxResolutionNoteLength,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_note.text),
          child: const Text('Resolve'),
        ),
      ],
    );
  }
}

/// The alert's state as the server reports it. Acknowledging never turns
/// this green: an acknowledged alert is still active until resolved.
class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.active,
    required this.raisedByMe,
    required this.acknowledged,
  });

  final bool active;
  final bool raisedByMe;

  /// Whether this user acknowledged it in this session.
  final bool acknowledged;

  @override
  Widget build(BuildContext context) {
    final accent = active ? AppColors.sosEmergency : AppColors.success;
    final title = active
        ? 'This SOS is active.'
        : 'This SOS has been resolved.';
    final subtitle = !active
        ? 'No further action is needed.'
        : raisedByMe
        ? 'Your Safe Circle has been alerted. Resolve it once you are safe.'
        : acknowledged
        ? 'It stays active until it is resolved.'
        : 'A member of your Safe Circle needs help.';

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: active
              ? AppColors.sosEmergencyBackground
              : AppColors.successSoft,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: accent.withValues(alpha: 0.35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: AppIconBadge(
                icon: active ? Icons.sos_rounded : Icons.check_circle_rounded,
                background: AppColors.surface,
                foreground: accent,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTextStyles.titleMedium.copyWith(color: accent),
                  ),
                  const SizedBox(height: 4),
                  Text(subtitle, style: AppTextStyles.bodyMedium),
                  if (acknowledged) ...[
                    const SizedBox(height: 10),
                    const _AcknowledgedChip(),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Neutral (not green) so it never reads as "resolved".
class _AcknowledgedChip extends StatelessWidget {
  const _AcknowledgedChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.borderStrong),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.done_all_rounded,
            size: 16,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              'You acknowledged this alert.',
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Semantics(
        liveRegion: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text('Loading SOS alert…', style: AppTextStyles.bodyMedium),
          ],
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ExcludeSemantics(
                child: AppIconBadge(
                  icon: Icons.cloud_off_rounded,
                  size: AppIconBadgeSize.large,
                  background: AppColors.surfaceAlt,
                  foreground: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodyLarge,
                ),
              ),
              const SizedBox(height: 20),
              AppButton(
                label: 'Retry',
                icon: Icons.refresh_rounded,
                onPressed: onRetry,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
