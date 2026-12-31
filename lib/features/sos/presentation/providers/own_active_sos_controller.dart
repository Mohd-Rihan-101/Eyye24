import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/storage/local_store.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../auth/presentation/providers/logout_hooks.dart';
import '../../domain/own_active_sos.dart';
import '../../domain/sos_alert.dart';
import 'sos_acknowledgement_events.dart';
import 'sos_api_providers.dart';

/// The SOS alerts the signed-in user raised that may still be active,
/// newest first. Remembered on this device (per user) so the sender can
/// always get back to their own alert and mark themselves safe: the backend
/// has no list of active alerts, and the sender gets no inbox record of
/// their own SOS.
///
///  * Remembered when `POST /families/{id}/sos` confirms an alert.
///  * Checked with `GET /families/{f}/sos/{s}` (SOS Details) when restored
///    (app start, sign-in), on app resume ([recheck]) and whenever the SOS
///    alert screen loads it.
///  * Forgotten ONLY when the server says it is over: a confirmed resolve,
///    `status: resolved`, or 404 / 403 (the alert or the membership no
///    longer exists). A network or server error keeps it, shown as "could
///    not check" — never guessed as resolved.
///  * Several can be remembered (a new SOS while an older one is still
///    open): the newest is shown first; an older one is dropped only once
///    the server says it is over.
///  * Per account: another account on this phone never sees it. Removed
///    from the device on logout.
class OwnActiveSosController extends Notifier<List<OwnActiveSosEntry>> {
  /// A resume within this time of the last check does not check again.
  static const Duration recheckInterval = Duration(seconds: 30);

  Object _session = Object();
  int? _userId;
  bool _logoutHookAdded = false;
  bool _checking = false;
  bool _checkAgain = false;
  DateTime? _lastCheck;

  /// When the trigger confirmed each alert raised in this session: one
  /// confirmed moments ago is not checked again.
  final Map<({String familyId, String sosId}), DateTime> _confirmedAt = {};
  Future<void> _writes = Future.value();

  @override
  List<OwnActiveSosEntry> build() {
    final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
    _userId = userId;
    final session = _session = Object();
    _checking = false;
    _checkAgain = false;
    _lastCheck = null;
    _confirmedAt.clear();
    if (!_logoutHookAdded) {
      _logoutHookAdded = true;
      ref.read(logoutHooksProvider).add(_forgetBeforeLogout);
    }
    // Someone acknowledged one of these alerts: ask the server now (the
    // banner and Notifications show the new responses).
    ref.listen(sosAcknowledgementEventsProvider, (_, event) {
      if (event == null || !_tracks(event.key)) return;
      // Even one confirmed moments ago: this is news from the server.
      _confirmedAt.remove(event.key);
      unawaited(recheck(force: true));
    });
    if (userId != null) {
      Future.microtask(() => _restore(session, userId));
    }
    return const [];
  }

  static String storageKey(int userId) => 'eyye24_local_own_active_sos_$userId';

  DateTime _now() => ref.read(ownSosClockProvider)();

  bool _isStale(Object session) =>
      !ref.mounted || !identical(session, _session);

  Future<void> _restore(Object session, int userId) async {
    if (_isStale(session)) return;
    final raw = await ref.read(localStoreProvider).read(storageKey(userId));
    if (_isStale(session)) return;
    final stored = <OwnActiveSos>[];
    if (raw != null) {
      try {
        final json = (jsonDecode(raw) as Map).cast<String, dynamic>();
        for (final item in json['alerts'] as List) {
          final record = OwnActiveSos.fromJson(
            (item as Map).cast<String, dynamic>(),
          );
          // Belt and braces: only this account's alerts.
          if (record.userId == userId) stored.add(record);
        }
      } catch (_) {
        // Unreadable (e.g. an older build): nothing to restore.
      }
    }
    // Anything remembered meanwhile (a send during restore) stays first and
    // needs no check: the trigger just confirmed it.
    final known = {for (final entry in state) entry.record.key};
    final restored = [
      for (final record in stored)
        if (!known.contains(record.key))
          OwnActiveSosEntry(record, OwnSosCheck.checking),
    ];
    if (restored.isEmpty) return;
    state = [...state, ...restored];
    await recheck(force: true);
  }

  /// Remembers an alert [userId] just raised (confirmed by the server). If
  /// that account is no longer signed in, it is still saved for it.
  void remember(SosAlert alert, {required int userId, String? circleName}) {
    final record = OwnActiveSos(
      sosId: alert.sosId,
      familyId: alert.familyId,
      userId: userId,
      triggeredAt: (alert.triggeredAt ?? _now()).toUtc(),
      circleName: circleName,
    );
    if (userId != _userId) {
      // Signed out or switched mid-request: save it for that account only.
      unawaited(_appendStored(record));
      return;
    }
    final older = [
      for (final entry in state)
        if (entry.record.key != record.key) entry,
    ];
    _confirmedAt[record.key] = _now();
    _commit([OwnActiveSosEntry(record, OwnSosCheck.active), ...older]);
    // A new SOS never silently replaces an older one: check the others.
    if (older.isNotEmpty) unawaited(recheck(force: true));
  }

  /// The SOS alert screen loaded [alert]: keep what the server says.
  void reportStatus(SosAlert alert) {
    final key = (familyId: alert.familyId, sosId: alert.sosId);
    if (!_tracks(key)) return;
    if (alert.isActive) {
      state = [
        for (final entry in state)
          entry.record.key == key
              ? entry.withServerAnswer(alert.responses)
              : entry,
      ];
    } else {
      forget(key);
    }
  }

  /// The server answered 404 or 403 for this alert: it is no longer valid.
  void reportGone(({String familyId, String sosId}) key) => forget(key);

  /// Removes one alert (resolved, or no longer valid on the server).
  void forget(({String familyId, String sosId}) key) {
    _confirmedAt.remove(key);
    if (!_tracks(key)) return;
    _commit([
      for (final entry in state)
        if (entry.record.key != key) entry,
    ]);
  }

  /// Checks every remembered alert with SOS Details, one at a time. On
  /// resume this runs at most once per [recheckInterval] unless [force].
  Future<void> recheck({bool force = false}) async {
    final session = _session;
    if (_isStale(session) || state.isEmpty) return;
    if (ref.read(sosRemoteDataSourceProvider) == null) return;
    final now = _now();
    final last = _lastCheck;
    if (!force && last != null && now.difference(last) < recheckInterval) {
      return;
    }
    if (_checking) {
      _checkAgain = true;
      return;
    }
    _checking = true;
    try {
      do {
        _checkAgain = false;
        _lastCheck = _now();
        await _checkAll(session);
      } while (_checkAgain && !_isStale(session));
    } finally {
      if (!_isStale(session)) _checking = false;
    }
  }

  Future<void> _checkAll(Object session) async {
    for (final entry in List.of(state)) {
      if (_isStale(session)) return;
      final remote = ref.read(sosRemoteDataSourceProvider);
      if (remote == null) return;
      final key = entry.record.key;
      if (!_tracks(key)) continue;
      final confirmed = _confirmedAt[key];
      if (confirmed != null && _now().difference(confirmed) < recheckInterval) {
        continue;
      }
      _setCheck(key, OwnSosCheck.checking);
      try {
        final alert = await remote.fetchDetails(
          familyId: key.familyId,
          sosId: key.sosId,
        );
        if (_isStale(session)) return;
        reportStatus(alert);
      } catch (e) {
        if (_isStale(session)) return;
        if (e is UnauthorizedException && e.statusCode == 401) {
          // Same as everywhere: the session ends (the record stays saved
          // for this account and is checked after the next sign-in).
          _setCheck(key, OwnSosCheck.couldNotCheck);
          try {
            await ref.read(authSessionProvider.notifier).expireSession();
          } catch (_) {}
          return;
        }
        if (isOwnSosGone(e)) {
          forget(key);
        } else {
          _setCheck(key, OwnSosCheck.couldNotCheck);
        }
      }
    }
  }

  bool _tracks(({String familyId, String sosId}) key) =>
      state.any((entry) => entry.record.key == key);

  void _setCheck(({String familyId, String sosId}) key, OwnSosCheck check) {
    state = [
      for (final entry in state)
        entry.record.key == key ? entry.withCheck(check) : entry,
    ];
  }

  /// New state, saved for the signed-in account.
  void _commit(List<OwnActiveSosEntry> entries) {
    state = entries;
    final userId = _userId;
    if (userId == null) return;
    _save(userId, [for (final entry in entries) entry.record]);
  }

  void _save(int userId, List<OwnActiveSos> records) {
    final store = ref.read(localStoreProvider);
    final key = storageKey(userId);
    // Writes run in order, so an older list never overwrites a newer one.
    _writes = _writes.then((_) {
      if (records.isEmpty) return store.delete(key);
      return store.write(
        key,
        jsonEncode({
          'alerts': [for (final record in records) record.toJson()],
        }),
      );
    });
  }

  /// Adds [record] to what is saved for an account that is not signed in.
  Future<void> _appendStored(OwnActiveSos record) async {
    final store = ref.read(localStoreProvider);
    final key = storageKey(record.userId);
    final records = <OwnActiveSos>[record];
    try {
      final raw = await store.read(key);
      if (raw != null) {
        final json = (jsonDecode(raw) as Map).cast<String, dynamic>();
        for (final item in json['alerts'] as List) {
          final old = OwnActiveSos.fromJson(
            (item as Map).cast<String, dynamic>(),
          );
          if (old.key != record.key) records.add(old);
        }
      }
    } catch (_) {}
    _save(record.userId, records);
  }

  /// Logout: remove this account's remembered alerts from the device.
  Future<void> _forgetBeforeLogout() async {
    final userId = _userId;
    if (!ref.mounted) return;
    state = const [];
    if (userId == null) return;
    _save(userId, const []);
    await _writes;
  }
}

/// Whether a SOS Details error means the alert is no longer valid for this
/// user: 404 (not found) or 403 (no longer allowed, e.g. left the circle).
/// Network, timeout, 5xx and unreadable answers are NOT.
bool isOwnSosGone(Object error) =>
    (error is ServerException && error.statusCode == 404) ||
    (error is UnauthorizedException && error.statusCode == 403);

final ownActiveSosProvider =
    NotifierProvider<OwnActiveSosController, List<OwnActiveSosEntry>>(
      OwnActiveSosController.new,
    );

/// The clock for re-check timing (overridden in tests).
final ownSosClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);
