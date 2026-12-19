import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../sos/presentation/providers/sos_api_providers.dart';
import '../../../sos/presentation/providers/sos_live_controllers.dart';
import '../../domain/app_notification.dart';
import '../notification_tap_router.dart';
import 'notification_center_controller.dart';
import 'notification_providers.dart';

/// What the server says about the SOS alert behind an inbox record.
enum InboxSosStatus {
  /// Being checked for the first time.
  checking,

  /// `GET /families/{f}/sos/{s}` returned `status: active`.
  active,

  /// The server returned `status: resolved`. Never checked again.
  resolved,

  /// The check failed (no connection, 403 no longer a member, 404, an
  /// unreadable answer). Never shown as active.
  unavailable,
}

/// The alert an inbox record points to: its `data.family_id` and
/// `data.sos_id`, when both are valid ids. Null for anything else, so a
/// record without usable ids is never checked or shown as active.
SosAlertKey? inboxSosKey(AppNotification notification) {
  if (notification.category != AppNotificationCategory.sosAlert) return null;
  final data = notification.payload?.data;
  if (data == null) return null;
  final familyId = notificationPayloadId(data['family_id']);
  final sosId = notificationPayloadId(data['sos_id']);
  if (familyId == null || sosId == null) return null;
  return (familyId: familyId, sosId: sosId);
}

/// Checks, with the existing `GET /families/{f}/sos/{s}` (SOS Details), the
/// SOS alerts that the server inbox lists, so an inbox record is shown as
/// an ACTIVE emergency only when the server says it still is. The inbox
/// record alone says nothing about that, and old alerts stay in the inbox.
///
/// Conservative, so the API is never hammered:
///  * only for the server inbox list (inbox API on, user signed in) and
///    only while the SOS API is available;
///  * only the [maxChecksPerRefresh] newest SOS records in the loaded list;
///  * one request at a time;
///  * an alert is re-checked at most once per [recheckInterval] (also
///    after a failure), and a resolved alert is never checked again;
///  * runs only when the inbox list changes (its loads are throttled
///    themselves) or on an explicit pull-to-refresh ([recheck]).
///
/// Read only: it never acknowledges, resolves or marks anything read. A 401
/// ends the session like everywhere else.
class InboxSosStatusController
    extends Notifier<Map<SosAlertKey, InboxSosStatus>> {
  static const int maxChecksPerRefresh = 5;
  static const Duration recheckInterval = Duration(seconds: 60);

  Object _session = Object();
  final Map<SosAlertKey, DateTime> _checkedAt = {};
  bool _running = false;
  bool _runAgain = false;

  @override
  Map<SosAlertKey, InboxSosStatus> build() {
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    final inbox = ref.watch(notificationHistoryRemoteDataSourceProvider);
    final sos = ref.watch(sosRemoteDataSourceProvider);
    final session = _session = Object();
    _checkedAt.clear();
    _running = false;
    _runAgain = false;
    if (inbox == null || sos == null) return const {};

    ref.listen(
      notificationCenterProvider.select((s) => (s.items, s.source)),
      (_, _) => _schedule(session),
    );
    Future.microtask(() => _schedule(session));
    return const {};
  }

  bool _isStale(Object session) =>
      !ref.mounted || !identical(session, _session);

  /// Pull-to-refresh: alerts not known to be resolved may be checked again
  /// right away (still at most [maxChecksPerRefresh], one at a time).
  void recheck() {
    _checkedAt.removeWhere((key, _) => state[key] != InboxSosStatus.resolved);
    _schedule(_session);
  }

  void _schedule(Object session) {
    if (_isStale(session)) return;
    if (_running) {
      _runAgain = true;
      return;
    }
    _running = true;
    _run(session);
  }

  Future<void> _run(Object session) async {
    try {
      do {
        _runAgain = false;
        await _checkOnce(session);
      } while (_runAgain && !_isStale(session));
    } finally {
      if (!_isStale(session)) _running = false;
    }
  }

  Future<void> _checkOnce(Object session) async {
    final remote = ref.read(sosRemoteDataSourceProvider);
    final center = ref.read(notificationCenterProvider);
    if (remote == null || center.source != NotificationHistorySource.server) {
      return;
    }
    final keys = <SosAlertKey>[];
    for (final item in center.items) {
      final key = inboxSosKey(item);
      if (key != null && !keys.contains(key)) keys.add(key);
      if (keys.length == maxChecksPerRefresh) break;
    }

    for (final key in keys) {
      if (_isStale(session)) return;
      final current = state[key];
      if (current == InboxSosStatus.resolved) continue;
      final now = ref.read(notificationClockProvider)();
      final last = _checkedAt[key];
      if (last != null && now.difference(last) < recheckInterval) continue;
      _checkedAt[key] = now;
      if (current == null) _set(key, InboxSosStatus.checking);

      InboxSosStatus result;
      try {
        final alert = await remote.fetchDetails(
          familyId: key.familyId,
          sosId: key.sosId,
        );
        result = alert.isActive
            ? InboxSosStatus.active
            : InboxSosStatus.resolved;
      } catch (e) {
        if (_isStale(session)) return;
        if (e is UnauthorizedException && e.statusCode == 401) {
          try {
            await ref.read(authSessionProvider.notifier).expireSession();
          } catch (_) {}
          return;
        }
        result = InboxSosStatus.unavailable;
      }
      if (_isStale(session)) return;
      _set(key, result);
    }
  }

  void _set(SosAlertKey key, InboxSosStatus status) {
    state = {...state, key: status};
  }
}

final inboxSosStatusProvider =
    NotifierProvider<
      InboxSosStatusController,
      Map<SosAlertKey, InboxSosStatus>
    >(InboxSosStatusController.new);

/// Unread inbox SOS records whose alert the server confirmed is still
/// active, each alert once, newest first (inbox order). Drives the Home
/// bell emphasis and the Home "active SOS" banner; empty whenever the inbox
/// or the SOS API is off.
final unreadActiveSosProvider =
    Provider<List<({AppNotification record, SosAlertKey alert})>>((ref) {
      final items = ref.watch(
        notificationCenterProvider.select((s) => s.items),
      );
      final statuses = ref.watch(inboxSosStatusProvider);
      final seen = <SosAlertKey>{};
      return [
        for (final item in items)
          if (!item.isRead)
            if (inboxSosKey(item) case final key?)
              if (statuses[key] == InboxSosStatus.active && seen.add(key))
                (record: item, alert: key),
      ];
    });

/// How many alerts [unreadActiveSosProvider] holds.
final unreadActiveSosCountProvider = Provider<int>(
  (ref) => ref.watch(unreadActiveSosProvider).length,
);
