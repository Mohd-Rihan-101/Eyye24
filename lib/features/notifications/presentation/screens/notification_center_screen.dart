import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_feature_placeholder.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../sos/domain/own_active_sos.dart';
import '../../../sos/presentation/providers/own_active_sos_controller.dart';
import '../../../sos/presentation/providers/sos_api_providers.dart';
import '../../../sos/presentation/providers/sos_live_controllers.dart';
import '../../domain/app_notification.dart';
import '../notification_tap_router.dart';
import '../providers/inbox_sos_status_controller.dart';
import '../providers/notification_center_controller.dart';
import '../widgets/notification_list_item.dart';

/// Notification Center: the in-app list behind the Home header bell.
///
/// Without the backend inbox API (today), this is NOT the account's
/// notification history: it lists the pushes this device received while the
/// app was open, held in memory only, and says so on screen. Read state is
/// local too.
///
/// With the inbox API (`NotificationHistorySource.server`), opening the
/// screen reloads the list, pull-to-refresh reloads it, the next page loads
/// near the end of the list (or via "Load more"), and a failed action is
/// shown above the list without hiding it. Read status is only shown once
/// the server confirms it — see [NotificationCenterController].
///
/// Tapping an entry marks it read and reuses [NotificationTapRouter], so a
/// tap here opens the same screen, behind the same session checks, as a tap
/// on the system notification.
class NotificationCenterScreen extends ConsumerStatefulWidget {
  const NotificationCenterScreen({super.key});

  @override
  ConsumerState<NotificationCenterScreen> createState() =>
      _NotificationCenterScreenState();
}

class _NotificationCenterScreenState
    extends ConsumerState<NotificationCenterScreen> {
  /// Refreshes the server list while this screen is open. Each tick is a
  /// no-op unless the app is in the foreground, and the controller adds its
  /// own throttle ([NotificationCenterController.refreshWhileOpen]).
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    // After the first frame: a provider can't be changed during a build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(notificationCenterProvider.notifier).reloadOnOpen();
    });
    _refreshTimer = Timer.periodic(
      NotificationCenterController.openRefreshInterval,
      (_) {
        if (!mounted) return;
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
          return;
        }
        ref.read(notificationCenterProvider.notifier).refreshWhileOpen();
      },
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  /// Pull-to-refresh: the list, then the SOS statuses it shows.
  Future<void> _refresh() async {
    await ref.read(notificationCenterProvider.notifier).load();
    if (!mounted) return;
    ref.read(inboxSosStatusProvider.notifier).recheck();
  }

  void _open(AppNotification notification) {
    ref.read(notificationCenterProvider.notifier).markRead(notification.id);
    final payload = notification.payload;
    if (payload == null) return;
    // Types without a screen of their own resolve to Home; this screen was
    // opened from Home, so navigating there would only dismiss the list.
    final destination = resolveNotificationDestination(
      payload,
      sosApiEnabled: ref.read(sosApiEnabledProvider),
    );
    if (destination.route == RoutePaths.home && destination.pushed == null) {
      return;
    }
    ref.read(notificationTapRouterProvider).handleTap(payload);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(notificationCenterProvider);
    final sosStatuses = ref.watch(inboxSosStatusProvider);
    final controller = ref.read(notificationCenterProvider.notifier);
    final isServer = state.source == NotificationHistorySource.server;

    Widget body;
    if (state.items.isNotEmpty) {
      body = _NotificationList(
        state: state,
        sosStatuses: sosStatuses,
        onOpen: _open,
        onMarkAllRead: controller.markAllRead,
        onLoadMore: controller.loadMore,
        onDismissError: controller.dismissError,
      );
    } else if (state.isLoading) {
      body = const AppLoader();
    } else if (state.error != null) {
      body = AppErrorView(message: state.error!, onRetry: controller.load);
    } else {
      body = _EmptyState(source: state.source);
    }
    // Only the server list has anything to refresh; the first load shows
    // its own loader instead.
    if (isServer && !(state.items.isEmpty && state.isLoading)) {
      body = RefreshIndicator(onRefresh: _refresh, child: body);
    }

    // The user's OWN active SOS is not in the inbox (the server notifies
    // the other members), so it is listed on top from what this device
    // remembers, whatever the inbox shows.
    final own = ref.watch(ownActiveSosProvider);
    if (own.isNotEmpty) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _SectionHeading(
                  key: ValueKey('notification-section-own-sos'),
                  title: 'Your SOS',
                ),
                for (final entry in own)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: NotificationListItem(
                      key: ValueKey('own-sos-${entry.record.sosId}'),
                      notification: ownSosNotification(entry),
                      sosStatus: ownSosInboxStatus(entry.check),
                      onTap: () => context.push(
                        RoutePaths.sosAlertFor(
                          entry.record.familyId,
                          entry.record.sosId,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(child: body),
        ],
      );
    }

    return AppScaffold(
      title: 'Notifications',
      // Navigation only: nothing is requested until the screen opens.
      actions: ref.watch(sosApiEnabledProvider)
          ? [
              IconButton(
                key: const ValueKey('notifications-active-sos'),
                tooltip: 'Active SOS',
                icon: const Icon(Icons.crisis_alert_rounded),
                onPressed: () => context.push(RoutePaths.sosActive),
              ),
            ]
          : null,
      body: body,
    );
  }
}

/// The user's own remembered SOS as a list entry, shown with the same
/// [NotificationListItem] as an inbox SOS. Read (no unread dot): it is the
/// user's own alert, not something new to them.
AppNotification ownSosNotification(OwnActiveSosEntry entry) {
  final record = entry.record;
  final line = entry.responseLine;
  final circle = record.circleName;
  return AppNotification(
    id: 'own-sos-${record.familyId}-${record.sosId}',
    category: AppNotificationCategory.sosAlert,
    title: circle == null
        ? 'You raised an SOS'
        : 'You raised an SOS in $circle',
    message: line == null
        ? 'Tap to open it and mark yourself safe.'
        : '$line. Tap to open it and mark yourself safe.',
    receivedAt: record.triggeredAt.toLocal(),
    isRead: true,
  );
}

/// The existing status labels: Active / Checking status… / Status
/// unavailable. Never "Resolved" (a resolved alert is no longer listed).
InboxSosStatus ownSosInboxStatus(OwnSosCheck check) => switch (check) {
  OwnSosCheck.active => InboxSosStatus.active,
  OwnSosCheck.checking => InboxSosStatus.checking,
  OwnSosCheck.couldNotCheck => InboxSosStatus.unavailable,
};

/// What the list does and does not contain, for each source.
String? _scopeNote(NotificationHistorySource source) {
  return switch (source) {
    NotificationHistorySource.deviceSession =>
      'Showing alerts received while the app was open on this device. '
          'Earlier notifications and read status are not synced with your '
          'account yet.',
    NotificationHistorySource.server => null,
  };
}

class _NotificationList extends StatelessWidget {
  const _NotificationList({
    required this.state,
    required this.sosStatuses,
    required this.onOpen,
    required this.onMarkAllRead,
    required this.onLoadMore,
    required this.onDismissError,
  });

  final NotificationCenterState state;
  final Map<SosAlertKey, InboxSosStatus> sosStatuses;
  final ValueChanged<AppNotification> onOpen;
  final VoidCallback onMarkAllRead;
  final VoidCallback onLoadMore;
  final VoidCallback onDismissError;

  /// How close to the end of the list the next page is requested.
  static const double _loadMoreExtent = 320;

  @override
  Widget build(BuildContext context) {
    final note = _scopeNote(state.source);
    final error = state.error;
    final now = DateTime.now();
    final sos = [
      for (final n in state.items)
        if (n.category == AppNotificationCategory.sosAlert) n,
    ];
    final others = [
      for (final n in state.items)
        if (n.category != AppNotificationCategory.sosAlert) n,
    ];

    Widget item(AppNotification notification) {
      final key = inboxSosKey(notification);
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: NotificationListItem(
          key: ValueKey(notification.id),
          notification: notification,
          now: now,
          sosStatus: key == null ? null : sosStatuses[key],
          onTap: () => onOpen(notification),
        ),
      );
    }

    final list = ListView(
      // Pull-to-refresh must work even when the list is shorter than the
      // screen.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        if (error != null) ...[
          _ErrorBanner(message: error, onDismiss: onDismissError),
          const SizedBox(height: 16),
        ],
        if (note != null) ...[
          AppNotice(message: note),
          const SizedBox(height: 16),
        ],
        // In the list rather than the app bar, where it would crowd the
        // centered title on narrow screens. A Wrap so the action drops to
        // its own line with large text instead of overflowing.
        if (state.unreadCount > 0) ...[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${state.unreadCount} unread',
                style: AppTextStyles.bodySmall,
              ),
              TextButton(
                onPressed: onMarkAllRead,
                child: const Text('Mark all read'),
              ),
            ],
          ),
          const SizedBox(height: 4),
        ],
        // Emergency alerts first, under their own heading, so an SOS is never
        // buried below ordinary updates. Without any, the list is as before.
        if (sos.isNotEmpty) ...[
          const _SectionHeading(
            key: ValueKey('notification-section-sos'),
            title: 'Emergency alerts',
          ),
          for (final notification in sos) item(notification),
          if (others.isNotEmpty)
            const _SectionHeading(
              key: ValueKey('notification-section-other'),
              title: 'Other notifications',
            ),
        ],
        for (final notification in others) item(notification),
        if (state.hasMore)
          Center(
            child: state.isLoadingMore
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox.square(
                      key: ValueKey('notification-load-more-progress'),
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                  )
                // Also the way in when the list is too short to scroll.
                : AppButton(
                    label: 'Load more',
                    variant: AppButtonVariant.text,
                    onPressed: onLoadMore,
                  ),
          ),
      ],
    );

    if (!state.hasMore) return list;
    // Requests the next page near the end of the list. The controller also
    // ignores a request while one is running, so the many scroll events
    // near the end send at most one page request at a time.
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.extentAfter < _loadMoreExtent &&
            !state.isLoadingMore &&
            !state.isLoading) {
          onLoadMore();
        }
        return false;
      },
      child: list,
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Semantics(
        header: true,
        child: Text(title, style: AppTextStyles.titleMedium),
      ),
    );
  }
}

/// A failed refresh / load-more / read action, shown above a list that
/// stays usable. Dismissible; the next successful load clears it too.
class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Stack(
      key: const ValueKey('notification-error-banner'),
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 40),
          child: AppNotice(
            message: message,
            icon: Icons.error_outline_rounded,
            tone: AppCardTone.warning,
          ),
        ),
        Positioned(
          top: 0,
          right: 0,
          child: IconButton(
            tooltip: 'Dismiss',
            icon: const Icon(Icons.close_rounded, size: 20),
            onPressed: onDismiss,
          ),
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.source});

  final NotificationHistorySource source;

  @override
  Widget build(BuildContext context) {
    final note = _scopeNote(source);

    // Centered when it fits, scrollable when it doesn't (small screens,
    // large text).
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        // So pull-to-refresh also works on an empty server list.
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (constraints.maxHeight - 48).clamp(0, double.infinity),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const AppFeaturePlaceholder(
                icon: Icons.notifications_none_rounded,
                title: 'No notifications yet',
                message:
                    'Family invitations, emergency alerts and safety '
                    'reminders will appear here.',
                badgeLabel: null,
              ),
              if (note != null) ...[
                const SizedBox(height: 24),
                AppNotice(message: note),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
