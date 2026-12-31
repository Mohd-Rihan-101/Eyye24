import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_feature_placeholder.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../family_contact/domain/family_contact.dart';
import '../../../family_contact/presentation/providers/family_contact_list_provider.dart'
    show isContactsConnectionError;
import '../../../location/presentation/providers/location_providers.dart';
import '../../../location/presentation/utils/location_freshness.dart';
import '../../../location/presentation/utils/location_time.dart';
import '../../../location/presentation/widgets/directions_action.dart';
import '../../../location/presentation/widgets/live_location_map.dart';
import '../../../location/presentation/widgets/member_marker.dart';
import '../providers/member_track_controller.dart';

/// How often the location is re-fetched while this screen is open and in
/// the foreground — the same interval as the Map tab.
const memberTrackRefreshInterval = Duration(seconds: 20);

// Fixed texts only: the backend's own message is never shown.
const _offlineText =
    'You appear to be offline. Check your internet connection and try again.';
const _errorText = "Could not load this member's location. Please try again.";
const _refreshFailedText =
    'Could not refresh. Showing the last information received.';

/// Lost Phone → Track: one Safe Circle member's live location.
///
/// Data comes from [memberTrackProvider] (the existing member location and
/// tracking-status endpoints); the backend decides whether the user may see
/// it. Refreshes every [memberTrackRefreshInterval] like the Map tab: only
/// while the app is in the foreground and this screen is visible, at once
/// on return, and never after the screen is closed.
///
/// [contact] is the route's `extra`; null (e.g. the app was restored on this
/// route) shows a "not available" message instead of guessing a member.
class MemberTrackScreen extends ConsumerStatefulWidget {
  const MemberTrackScreen({super.key, required this.contact});

  final FamilyContact? contact;

  @override
  ConsumerState<MemberTrackScreen> createState() => _MemberTrackScreenState();
}

class _MemberTrackScreenState extends ConsumerState<MemberTrackScreen> {
  Timer? _timer;
  AppLifecycleListener? _lifecycle;
  bool _foreground = true;
  bool _visible = true;

  MemberTrackTarget? get _target {
    final contact = widget.contact;
    final userId = contact?.userId;
    if (contact == null || userId == null || contact.circleIds.isEmpty) {
      return null;
    }
    return MemberTrackTarget(userId: userId, circleIds: contact.circleIds);
  }

  @override
  void initState() {
    super.initState();
    if (_target == null) return;
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        final foreground = state == AppLifecycleState.resumed;
        if (foreground && !_foreground) _refresh();
        _foreground = foreground;
      },
    );
    _timer = Timer.periodic(memberTrackRefreshInterval, (_) {
      if (_foreground && _visible) _refresh();
    });
    Future.microtask(_refresh);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }

  void _refresh() {
    final target = _target;
    if (!mounted || target == null) return;
    unawaited(ref.read(memberTrackProvider(target).notifier).refresh());
  }

  @override
  Widget build(BuildContext context) {
    final contact = widget.contact;
    final target = _target;
    if (contact == null || target == null) {
      return AppScaffold(
        title: contact?.name ?? 'Track',
        body: const _Message(
          icon: Icons.location_off_rounded,
          title: 'Location not available',
          message:
              "This member's location can't be shown. Go back and choose "
              'them again from Lost Phone.',
        ),
      );
    }

    // Covered by another route: pause; shown again: refresh at once.
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) Future.microtask(_refresh);
    _visible = visible;

    final state = ref.watch(memberTrackProvider(target));
    // Keeps "Updated 4 min ago" true between refreshes.
    ref.watch(locationTickerProvider);
    final now = ref.watch(locationClockProvider)();

    return AppScaffold(
      title: contact.name,
      actions: [
        IconButton(
          tooltip: 'Refresh location',
          onPressed: state.isRefreshing ? null : _refresh,
          icon: state.isRefreshing
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh_rounded),
        ),
      ],
      body: switch (state.phase) {
        MemberTrackPhase.loading => const AppLoader(),
        MemberTrackPhase.error => AppErrorView(
          message: isContactsConnectionError(state.refreshError)
              ? _offlineText
              : _errorText,
          onRetry: _refresh,
        ),
        _ => _content(contact, state, now),
      },
    );
  }

  Widget _content(FamilyContact contact, MemberTrackState state, DateTime now) {
    return RefreshIndicator(
      onRefresh: () =>
          ref.read(memberTrackProvider(_target!).notifier).refresh(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          if (state.refreshError != null) ...[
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
          _MemberHeader(contact: contact),
          const SizedBox(height: 16),
          ...switch (state.phase) {
            MemberTrackPhase.sharingOff => [
              _Message(
                icon: Icons.location_disabled_rounded,
                title: 'Location sharing is off',
                message:
                    '${contact.name} is not sharing their location with you. '
                    'They can turn it on in Live Location settings on their '
                    'phone.',
              ),
            ],
            MemberTrackPhase.noLocation => [
              _Message(
                icon: Icons.location_searching_rounded,
                title: 'No location yet',
                message:
                    '${contact.name} has not sent a location yet. It appears '
                    'here as soon as their phone shares one.',
              ),
            ],
            _ => _located(contact, state, now),
          },
        ],
      ),
    );
  }

  List<Widget> _located(
    FamilyContact contact,
    MemberTrackState state,
    DateTime now,
  ) {
    final location = state.location!;
    var freshness = freshnessOf(location, now);
    // The server's own staleness flag wins, as on the Map tab.
    if (state.status?.isStale == true &&
        freshness != LocationFreshness.unavailable) {
      freshness = LocationFreshness.outdated;
    }
    final at = location.recordedAt;
    final updated = at == null
        ? null
        : 'Last updated ${formatUpdatedAgo(at, now: now)}';
    final outdated = freshness == LocationFreshness.outdated;
    return [
      if (outdated) ...[
        AppNotice(
          tone: AppCardTone.warning,
          icon: Icons.history_rounded,
          message: ['Location may be outdated.', ?updated].join(' '),
        ),
        const SizedBox(height: 12),
      ],
      LiveLocationMap(
        key: const ValueKey('member-track-map'),
        latitude: location.latitude!,
        longitude: location.longitude!,
        accuracy: location.accuracy,
        title: contact.name,
        style: MemberMarkerStyle(
          label: initialsOf(contact.name),
          color: memberColor(contact.userId ?? '', isYou: false),
          isYou: false,
          selected: true,
        ),
        dimmed: outdated,
        height: memberTrackMapHeight(MediaQuery.sizeOf(context).height),
      ),
      const SizedBox(height: 12),
      DirectionsAction.toMember(
        location: location,
        freshness: freshness,
        now: now,
      ),
      const SizedBox(height: 12),
      AppCard(
        radius: 20,
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            _InfoRow(
              icon: outdated
                  ? Icons.history_rounded
                  : Icons.check_circle_rounded,
              iconColor: outdated ? AppColors.warning : AppColors.success,
              text: freshnessLabel(freshness, location, now),
            ),
            if (updated != null)
              _InfoRow(icon: Icons.schedule_rounded, text: updated),
            if (location.accuracy case final accuracy?)
              _InfoRow(
                icon: Icons.gps_fixed_rounded,
                text: 'Accuracy ${formatAccuracy(accuracy)}',
              ),
            if (location.batteryLevel case final battery?)
              _InfoRow(
                icon: battery <= 15
                    ? Icons.battery_alert_rounded
                    : Icons.battery_std_rounded,
                text: 'Battery $battery%',
              ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Text(
        'Refreshes automatically every '
        '${memberTrackRefreshInterval.inSeconds} seconds while this screen is '
        'open.',
        textAlign: TextAlign.center,
        style: AppTextStyles.bodySmall.copyWith(fontSize: 12),
      ),
    ];
  }
}

class _MemberHeader extends StatelessWidget {
  const _MemberHeader({required this.contact});

  final FamilyContact contact;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      CircleAvatar(
        radius: 22,
        backgroundColor: AppColors.navySoft,
        child: Text(
          contact.initial,
          style: AppTextStyles.titleMedium.copyWith(
            fontSize: 17.6,
            color: AppColors.navy,
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          contact.subtitle,
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.textSecondary,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ],
  );
}

/// The Track map's height: about half the screen, at least 280 so it is
/// usable on small phones, and at most 560 on tall ones.
double memberTrackMapHeight(double screenHeight) =>
    (screenHeight * 0.5).clamp(280.0, 560.0);

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text, this.iconColor});

  final IconData icon;
  final String text;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Icon(icon, size: 18, color: iconColor ?? AppColors.textSecondary),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: AppTextStyles.bodyMedium)),
      ],
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 32),
    child: AppFeaturePlaceholder(
      icon: icon,
      title: title,
      message: message,
      badgeLabel: null,
    ),
  );
}
