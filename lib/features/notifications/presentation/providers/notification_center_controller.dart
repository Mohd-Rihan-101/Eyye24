import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../auth/presentation/providers/auth_error_mapper.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../domain/app_notification.dart';
import '../../domain/notification_payload.dart';
import '../../domain/push_message.dart';
import 'notification_providers.dart';

/// Where the entries in [NotificationCenterState.items] came from. The
/// screen states this openly so a short, local list is never mistaken for
/// the account's full history.
enum NotificationHistorySource {
  /// Pushes received on this device while the app was open, kept in memory
  /// only. Not a history: anything that arrived while the app was in the
  /// background or closed, or on another device, is missing, and it is gone
  /// when the app restarts.
  deviceSession,

  /// Loaded from the backend's notification inbox API (proposed contract,
  /// not enabled yet — see `notificationHistoryRemoteDataSourceProvider`).
  server,
}

class NotificationCenterState {
  const NotificationCenterState({
    this.items = const [],
    this.source = NotificationHistorySource.deviceSession,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.currentPage = 0,
    this.hasMore = false,
    this.serverUnreadCount,
    this.error,
  });

  /// Newest first.
  final List<AppNotification> items;
  final NotificationHistorySource source;
  final bool isLoading;
  final bool isLoadingMore;

  /// Server pagination: the last page loaded (0 = none) and whether more
  /// pages exist. Unused for the other sources.
  final int currentPage;
  final bool hasMore;

  /// `GET /notifications/unread-count` — covers pages not loaded yet. Null
  /// when not from the server (or that request failed).
  final int? serverUnreadCount;
  final String? error;

  int get unreadCount =>
      serverUnreadCount ?? items.where((item) => !item.isRead).length;

  NotificationCenterState copyWith({
    List<AppNotification>? items,
    NotificationHistorySource? source,
    bool? isLoading,
    bool? isLoadingMore,
    int? currentPage,
    bool? hasMore,
    int? serverUnreadCount,
    String? error,
    bool clearError = false,
  }) {
    return NotificationCenterState(
      items: items ?? this.items,
      source: source ?? this.source,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      currentPage: currentPage ?? this.currentPage,
      hasMore: hasMore ?? this.hasMore,
      serverUnreadCount: serverUnreadCount ?? this.serverUnreadCount,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// The in-app notification list behind the Home bell and the Notification
/// Center screen.
///
/// Without a [NotificationHistoryRemoteDataSource] (today: the inbox API is
/// only a proposed contract), this holds, in memory only, the pushes
/// [PushNotificationController] received while the app was in the
/// foreground. Nothing is persisted or sent anywhere, and read state is
/// local to this run of the app.
///
/// With one, the list is the server's: loaded page by page, read status is
/// sent to the server and only shown once the server confirms it, and a
/// foreground push reloads the first page instead of inserting a local
/// copy (which would duplicate the server's entry).
///
/// The list belongs to the signed-in user: it is dropped whenever the user
/// changes (logout, session expiry, another account), so one account's
/// notifications are never shown to the next.
class NotificationCenterController extends Notifier<NotificationCenterState> {
  /// Enough for a session; older entries are dropped (local source only).
  static const int _maxItems = 50;

  static const int _perPage = 20;

  /// Identifies the current [build]; async work started under an older one
  /// must not touch state.
  Object _session = Object();

  /// Bumped by every [load]. A page request answers only if no newer
  /// [load] started since — otherwise an older response (a slower reload,
  /// or a [loadMore] page) would overwrite or be appended to the new list.
  int _listRequest = 0;

  /// Ids with a `PATCH /notifications/{id}/read` in flight, so the same
  /// record is never marked twice at once (e.g. a Notification Center tap,
  /// whose payload can also carry the record's `notification_id`).
  final Set<String> _markingRead = {};

  /// When the last [load] started; throttles [refreshOnResume].
  DateTime? _lastLoadStartedAt;

  /// The minimum gap between a load and a refresh on app resume.
  static const Duration resumeRefreshInterval = Duration(seconds: 30);

  @override
  NotificationCenterState build() {
    final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
    final remote = ref.watch(notificationHistoryRemoteDataSourceProvider);
    final session = _session = Object();
    _markingRead.clear();
    _lastLoadStartedAt = null;
    if (userId == null || remote == null) {
      return const NotificationCenterState();
    }

    Future.microtask(() {
      if (!_isStale(session)) load();
    });
    return const NotificationCenterState(
      source: NotificationHistorySource.server,
      isLoading: true,
    );
  }

  bool _isStale(Object session) =>
      !ref.mounted || !identical(session, _session);

  /// Loads the first page (and the unread count) from the backend. Also the
  /// Retry action. Does nothing while there is no inbox API.
  Future<void> load() async {
    final remote = ref.read(notificationHistoryRemoteDataSourceProvider);
    if (remote == null) return;
    final session = _session;
    final request = ++_listRequest;
    bool superseded() => _isStale(session) || request != _listRequest;
    _lastLoadStartedAt = ref.read(notificationClockProvider)();
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final page = await remote.fetchPage(perPage: _perPage);
      if (superseded()) return;
      int? unread;
      try {
        unread = await remote.fetchUnreadCount();
      } catch (_) {
        // The list is still correct; the badge falls back to the loaded
        // items' count.
      }
      if (superseded()) return;
      state = NotificationCenterState(
        items: page.items,
        source: NotificationHistorySource.server,
        currentPage: page.currentPage,
        hasMore: page.hasMore,
        serverUnreadCount: unread,
      );
    } catch (e) {
      if (superseded()) return;
      state = state.copyWith(
        isLoading: false,
        // A loadMore this load superseded will never clear its own flag.
        isLoadingMore: false,
        error: describeAuthError(
          e,
          fallback: 'Could not load your notifications. Please try again.',
        ),
      );
      await _expireIfUnauthenticated(e);
    }
  }

  /// Called when the Notification Center opens: reloads the server list so
  /// it isn't only as fresh as the Home badge's first load. Skipped while a
  /// load is already running (e.g. the initial one this provider started),
  /// and for the local sources, which have nothing to reload.
  Future<void> reloadOnOpen() async {
    if (state.source != NotificationHistorySource.server || state.isLoading) {
      return;
    }
    await load();
  }

  /// Called when the app returns to the foreground: pushes that arrived
  /// while it was in the background never reached [addFromPush], so the
  /// server list and unread count are reloaded. Only for the server list,
  /// never while a load is running, and at most once per
  /// [resumeRefreshInterval] since the last load of any kind.
  Future<void> refreshOnResume() async {
    if (state.source != NotificationHistorySource.server || state.isLoading) {
      return;
    }
    final last = _lastLoadStartedAt;
    final now = ref.read(notificationClockProvider)();
    if (last != null && now.difference(last) < resumeRefreshInterval) return;
    await load();
  }

  /// How often the Notification Center refreshes the server list while it
  /// is open and the app is in the foreground (the screen's timer).
  static const Duration openRefreshInterval = Duration(seconds: 45);

  /// The Notification Center's periodic refresh. Same guards as
  /// [refreshOnResume]: server list only, never while a load is running,
  /// and never sooner than [resumeRefreshInterval] after the last load of
  /// any kind (so a pull-to-refresh or a resume just before postpones it).
  Future<void> refreshWhileOpen() => refreshOnResume();

  /// Hides the last error (the screen's dismiss action). The data is
  /// untouched.
  void dismissError() {
    if (state.error == null) return;
    state = state.copyWith(clearError: true);
  }

  /// Appends the next server page. No-op when there is none or a load is
  /// already running.
  Future<void> loadMore() async {
    final remote = ref.read(notificationHistoryRemoteDataSourceProvider);
    if (remote == null ||
        state.source != NotificationHistorySource.server ||
        !state.hasMore ||
        state.isLoading ||
        state.isLoadingMore) {
      return;
    }
    final session = _session;
    final request = _listRequest;
    bool superseded() => _isStale(session) || request != _listRequest;
    state = state.copyWith(isLoadingMore: true, clearError: true);
    try {
      final page = await remote.fetchPage(
        page: state.currentPage + 1,
        perPage: _perPage,
      );
      if (superseded()) return;
      final known = {for (final item in state.items) item.id};
      state = state.copyWith(
        items: [
          ...state.items,
          // A new notification arriving between pages shifts the server's
          // pages by one; skip the repeat.
          ...page.items.where((item) => !known.contains(item.id)),
        ],
        currentPage: page.currentPage,
        hasMore: page.hasMore,
        isLoadingMore: false,
      );
    } catch (e) {
      if (superseded()) return;
      state = state.copyWith(
        isLoadingMore: false,
        error: describeAuthError(
          e,
          fallback: 'Could not load more notifications. Please try again.',
        ),
      );
      await _expireIfUnauthenticated(e);
    }
  }

  /// Adds a push that arrived while the app was in the foreground. Called by
  /// [PushNotificationController], which has already checked that it is
  /// addressed to the signed-in user and is not a duplicate delivery.
  void addFromPush(PushMessage message, NotificationPayload payload) {
    if (!message.hasNotification) return;
    if (state.source == NotificationHistorySource.server) {
      // The server has its own record of it, with its own id.
      load();
      return;
    }
    final id = message.messageId ?? 'local-${DateTime.now().microsecondsSinceEpoch}';
    final current = state.items;
    if (current.any((item) => item.id == id)) return;

    final category = AppNotificationCategory.fromType(payload.type);
    final title = message.title?.trim() ?? '';
    final item = AppNotification(
      id: id,
      category: category,
      title: title.isEmpty ? category.label : title,
      message: message.body?.trim() ?? '',
      receivedAt: DateTime.now(),
      payload: payload,
    );
    state = state.copyWith(
      items: [item, ...current].take(_maxItems).toList(),
    );
  }

  /// Local only, unless the list is the server's: then `PATCH
  /// /notifications/{id}/read` first, and the item is shown read only once
  /// the server confirms it.
  Future<void> markRead(String id) async {
    if (!state.items.any((item) => item.id == id && !item.isRead)) return;
    final remote = ref.read(notificationHistoryRemoteDataSourceProvider);
    if (remote != null && state.source == NotificationHistorySource.server) {
      final session = _session;
      if (!_markingRead.add(id)) return;
      try {
        await remote.markRead(id);
      } catch (e) {
        if (_isStale(session)) return;
        state = state.copyWith(
          error: describeAuthError(
            e,
            fallback: 'Could not mark the notification as read.',
          ),
        );
        await _expireIfUnauthenticated(e);
        return;
      } finally {
        _markingRead.remove(id);
      }
      if (_isStale(session)) return;
      final unread = state.serverUnreadCount;
      state = state.copyWith(
        serverUnreadCount: unread == null || unread == 0 ? unread : unread - 1,
      );
    }
    state = state.copyWith(
      items: [
        for (final item in state.items)
          item.id == id ? item.copyWith(isRead: true) : item,
      ],
    );
  }

  /// A tapped system notification carried this inbox record's id
  /// (`data.notification_id`): `PATCH /notifications/{id}/read` — whether or
  /// not the record is in the loaded list — then reload the list and unread
  /// count, so the badge shows the server's state.
  ///
  /// Only for the server list (inbox API on, user signed in). Skipped for a
  /// record already shown read, or one already being marked (a
  /// Notification Center tap marks its own record). A failure is not shown
  /// as an error — the user tapped a system notification, not this list, and
  /// a `404` (deleted, or not this user's) is possible — but the list is
  /// still reloaded.
  Future<void> markReadFromNotificationTap(String id) async {
    final remote = ref.read(notificationHistoryRemoteDataSourceProvider);
    if (remote == null || state.source != NotificationHistorySource.server) {
      return;
    }
    if (state.items.any((item) => item.id == id && item.isRead)) return;
    if (!_markingRead.add(id)) return;
    final session = _session;
    try {
      await remote.markRead(id);
    } catch (e) {
      AppLogger.warning(
        'Could not mark the tapped notification as read (${e.runtimeType}).',
      );
      if (e is UnauthorizedException && e.statusCode == 401) {
        if (!_isStale(session)) await _expireIfUnauthenticated(e);
        return;
      }
    } finally {
      _markingRead.remove(id);
    }
    if (_isStale(session)) return;
    await load();
  }

  /// Local only, unless the list is the server's: then `POST
  /// /notifications/read-all` first.
  Future<void> markAllRead() async {
    if (state.unreadCount == 0) return;
    final remote = ref.read(notificationHistoryRemoteDataSourceProvider);
    if (remote != null && state.source == NotificationHistorySource.server) {
      final session = _session;
      try {
        await remote.markAllRead();
      } catch (e) {
        if (_isStale(session)) return;
        state = state.copyWith(
          error: describeAuthError(
            e,
            fallback: 'Could not mark your notifications as read.',
          ),
        );
        await _expireIfUnauthenticated(e);
        return;
      }
      if (_isStale(session)) return;
      state = state.copyWith(serverUnreadCount: 0);
    }
    state = state.copyWith(
      items: [for (final item in state.items) item.copyWith(isRead: true)],
    );
  }

  /// A 401 ends the session (the router then opens Login), as in every
  /// other feature. Anything else is only shown as an error.
  Future<void> _expireIfUnauthenticated(Object error) async {
    if (error is! UnauthorizedException || error.statusCode != 401) return;
    try {
      await ref.read(authSessionProvider.notifier).expireSession();
    } catch (_) {}
  }
}

final notificationCenterProvider =
    NotifierProvider<NotificationCenterController, NotificationCenterState>(
      NotificationCenterController.new,
    );
