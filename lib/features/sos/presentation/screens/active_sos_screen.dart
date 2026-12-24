import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_feature_placeholder.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../notifications/presentation/utils/notification_time.dart';
import '../../domain/active_sos_alert.dart';
import '../providers/active_sos_list_controller.dart';

/// How often the list is re-fetched while this screen is visible and the
/// app is in the foreground.
const activeSosRefreshInterval = Duration(seconds: 30);

const _refreshFailedText = 'Could not refresh. This list may be out of date.';

/// Every active SOS in the user's Safe Circles ([activeSosListProvider]).
/// A row opens the existing SOS alert screen, where acknowledging and
/// resolving stay.
///
/// Refreshes like the Map tab and Lost Phone's Track screen: only while the
/// app is in the foreground and this screen is visible, at once on return,
/// and never after the screen is closed.
class ActiveSosScreen extends ConsumerStatefulWidget {
  const ActiveSosScreen({super.key});

  @override
  ConsumerState<ActiveSosScreen> createState() => _ActiveSosScreenState();
}

class _ActiveSosScreenState extends ConsumerState<ActiveSosScreen> {
  late final Timer _timer;
  late final AppLifecycleListener _lifecycle;
  bool _foreground = true;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        final foreground = state == AppLifecycleState.resumed;
        if (foreground && !_foreground && _visible) unawaited(_refresh());
        _foreground = foreground;
      },
    );
    _timer = Timer.periodic(activeSosRefreshInterval, (_) {
      if (_foreground && _visible) unawaited(_refresh());
    });
    Future.microtask(_refresh);
  }

  @override
  void dispose() {
    _timer.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    await ref.read(activeSosListProvider.notifier).refresh();
  }

  Future<void> _openMap(ActiveSosAlert alert) async {
    final opened = await ref.read(sosMapLauncherProvider)(
      sosMapUri(alert.latitude!, alert.longitude!),
    );
    if (opened || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Could not open the map on this phone.')),
      );
  }

  @override
  Widget build(BuildContext context) {
    // Covered by another route: pause; shown again: refresh at once.
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) Future.microtask(_refresh);
    _visible = visible;

    final state = ref.watch(activeSosListProvider);
    final alerts = state.alerts;
    final Widget body;
    if (alerts != null) {
      body = RefreshIndicator(
        onRefresh: _refresh,
        child: _list(alerts, state),
      );
    } else if (state.error != null && !state.isRefreshing) {
      // Scrolls when large text makes it taller than a small screen.
      body = Center(
        child: SingleChildScrollView(
          child: AppErrorView(message: state.error!, onRetry: _refresh),
        ),
      );
    } else {
      body = const AppLoader();
    }
    return AppScaffold(title: 'Active SOS', body: body);
  }

  Widget _list(List<ActiveSosAlert> alerts, ActiveSosListState state) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        if (state.error != null) ...[
          const AppNotice(
            tone: AppCardTone.warning,
            icon: Icons.sync_problem_rounded,
            message: _refreshFailedText,
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: state.isRefreshing ? null : _refresh,
              child: const Text('Retry'),
            ),
          ),
        ],
        if (alerts.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4, vertical: 40),
            child: AppFeaturePlaceholder(
              icon: Icons.health_and_safety_outlined,
              title: 'No active SOS in your circles',
              message:
                  'When a Safe Circle member raises an SOS, it appears here '
                  'until it is resolved.',
              badgeLabel: null,
            ),
          )
        else
          for (final alert in alerts)
            Padding(
              key: ValueKey('active-sos-${alert.familyId}-${alert.sosId}'),
              padding: const EdgeInsets.only(bottom: 10),
              child: _AlertCard(
                alert: alert,
                onTap: () => context.push(
                  RoutePaths.sosAlertFor(alert.familyId, alert.sosId),
                ),
                onViewMap: () => _openMap(alert),
              ),
            ),
      ],
    );
  }
}

class _AlertCard extends StatelessWidget {
  const _AlertCard({
    required this.alert,
    required this.onTap,
    required this.onViewMap,
  });

  final ActiveSosAlert alert;
  final VoidCallback onTap;
  final VoidCallback onViewMap;

  @override
  Widget build(BuildContext context) {
    final triggeredAt = alert.triggeredAt;
    return AppCard(
      radius: 20,
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const CircleAvatar(
                radius: 22,
                backgroundColor: AppColors.sosEmergencyBackground,
                child: Icon(Icons.sos_rounded, color: AppColors.sosEmergency),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      alert.familyName ?? 'Safe Circle',
                      style: AppTextStyles.titleMedium.copyWith(fontSize: 15),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      alert.raisedByMe
                          ? 'You'
                          : alert.triggeredByName ??
                                'A member of this Safe Circle',
                      style: AppTextStyles.bodyMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (triggeredAt != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        formatNotificationTime(triggeredAt.toLocal()),
                        style: AppTextStyles.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textSecondary,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const _Chip(
                label: 'Active',
                foreground: AppColors.sosEmergency,
                background: AppColors.sosEmergencyBackground,
              ),
              // Neutral, never green: it must not read as "resolved".
              if (alert.acknowledgedByMe)
                const _Chip(
                  label: 'Acknowledged',
                  icon: Icons.done_all_rounded,
                  foreground: AppColors.textPrimary,
                  background: AppColors.surfaceAlt,
                ),
              if (alert.ackCount > 0)
                Text(
                  '${alert.ackCount} acknowledged',
                  style: AppTextStyles.bodySmall,
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (alert.hasLocation)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: onViewMap,
                icon: const Icon(Icons.map_outlined, size: 18),
                label: const Text('View on map'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.navy,
                  foregroundColor: AppColors.textOnPrimary,
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  textStyle: AppTextStyles.buttonText.copyWith(fontSize: 13.5),
                ),
              ),
            )
          else
            Row(
              children: [
                const Icon(
                  Icons.location_off_outlined,
                  size: 16,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Location not shared',
                    style: AppTextStyles.bodySmall,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.foreground,
    required this.background,
    this.icon,
  });

  final String label;
  final Color foreground;
  final Color background;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 14, color: foreground),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(
            label,
            style: AppTextStyles.bodySmall.copyWith(
              color: foreground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}
