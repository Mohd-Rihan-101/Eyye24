import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/network/retry_policy.dart';
import '../../../../core/storage/local_store.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../location/presentation/providers/location_providers.dart';
import '../../../notifications/presentation/providers/notification_providers.dart';
import '../../data/safety_reminder_local_store.dart';
import '../../data/safety_reminder_remote_data_source.dart';
import '../../data/safety_reminder_repository.dart';
import '../../domain/safety_reminder.dart';

/// The device clock. Overridable in tests.
final safetyReminderClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// `GET/PUT /safety-reminder`, `POST /safety-reminder/check-in` over the
/// shared authenticated client. Overridable in tests.
final safetyReminderRemoteDataSourceProvider =
    Provider<SafetyReminderRemoteDataSource>(
      (ref) => SafetyReminderRemoteDataSourceImpl(
        ref.watch(authApiClientProvider),
        now: ref.watch(safetyReminderClockProvider),
      ),
    );

/// Retries for a check-in (same uuid every time). Overridable in tests.
final safetyReminderRetryPolicyProvider = Provider<RetryPolicy>(
  (ref) => const RetryPolicy(),
);

final safetyReminderRepositoryProvider = Provider<SafetyReminderRepository>(
  (ref) => SafetyReminderRepository(
    remote: ref.watch(safetyReminderRemoteDataSourceProvider),
    local: SafetyReminderLocalStore(ref.watch(localStoreProvider)),
    retryPolicy: ref.watch(safetyReminderRetryPolicyProvider),
  ),
);

/// What the Safety Reminder screen and Home's card show.
class SafetyReminderState {
  const SafetyReminderState({
    this.reminder,
    this.notAvailable = false,
    this.isStale = false,
    this.pendingCheckIn,
    this.isSaving = false,
    this.isCheckingIn = false,
  });

  /// The backend answered `404`: Safety Reminder is not deployed on this
  /// server yet. Nothing is shown in place of real data.
  const SafetyReminderState.unavailable() : this(notAvailable: true);

  /// The server's reminder (or, while [isSaving] / [isCheckingIn], the
  /// optimistic copy). Null when signed out or [notAvailable].
  final SafetyReminder? reminder;

  final bool notAvailable;

  /// [reminder] is the last copy saved on this device: the server could not
  /// be reached.
  final bool isStale;

  /// A check-in waiting to be sent (no connection when it was pressed).
  final PendingCheckIn? pendingCheckIn;

  final bool isSaving;
  final bool isCheckingIn;

  SafetyReminderState copyWith({
    SafetyReminder? reminder,
    bool? isStale,
    PendingCheckIn? Function()? pendingCheckIn,
    bool? isSaving,
    bool? isCheckingIn,
  }) {
    return SafetyReminderState(
      reminder: reminder ?? this.reminder,
      notAvailable: notAvailable,
      isStale: isStale ?? this.isStale,
      pendingCheckIn: pendingCheckIn != null
          ? pendingCheckIn()
          : this.pendingCheckIn,
      isSaving: isSaving ?? this.isSaving,
      isCheckingIn: isCheckingIn ?? this.isCheckingIn,
    );
  }
}

/// The result of [SafetyReminderController.save] or
/// [SafetyReminderController.checkIn], for the screen's message.
enum SafetyReminderOutcome {
  saved,
  checkedIn,

  /// The server had already recorded this check-in (a retry): `200`,
  /// `replayed: true`.
  alreadyCheckedIn,

  /// No connection: the check-in is saved on this phone and sent later
  /// with the same uuid.
  queued,

  /// No connection: the settings were NOT saved.
  offline,

  /// `409`: the reminder is off on the server.
  reminderOff,

  /// `422`.
  invalid,

  /// `404`: not deployed on this server yet.
  notAvailable,

  /// `401`: signed out.
  sessionExpired,
  failed,

  /// Another save / check-in is still running.
  busy,
}

typedef SafetyReminderResult = ({
  SafetyReminderOutcome outcome,
  String? message,
});

/// The signed-in user's Safety Reminder, from the server.
///
/// * `build` loads `GET /safety-reminder` for the current account (and
///   rebuilds when the account changes). Offline it falls back to the last
///   server copy saved on this phone, marked [SafetyReminderState.isStale];
///   with no copy it is an error (Retry). A `404` is
///   [SafetyReminderState.unavailable]; a `401` ends the session.
/// * [save] and [checkIn] are optimistic: the new state shows at once and
///   is replaced by the server's answer, or rolled back on failure.
/// * Each check-in press gets one `check_in_uuid`. It is saved on the phone
///   before the request and reused for every retry until the server
///   confirms it (or rejects it for good), so offline presses are queued
///   and sent later ([flushPendingCheckIn]: on reconnect, on resume, and
///   after each load) without ever recording twice.
class SafetyReminderController extends AsyncNotifier<SafetyReminderState> {
  int? _userId;
  DateTime? _lastLoadedAt;

  SafetyReminderRepository get _repository =>
      ref.read(safetyReminderRepositoryProvider);

  DateTime _now() => ref.read(safetyReminderClockProvider)();

  @override
  Future<SafetyReminderState> build() async {
    final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
    _userId = userId;
    _lastLoadedAt = null;
    if (userId == null) return const SafetyReminderState();

    _listenForReconnect();
    final repository = ref.watch(safetyReminderRepositoryProvider);
    final pending = await repository.pending(userId);
    try {
      final reminder = await repository.fetch(userId);
      _lastLoadedAt = _now();
      if (pending != null) _flushSoon();
      return SafetyReminderState(reminder: reminder, pendingCheckIn: pending);
    } catch (error) {
      switch (_failureOf(error)) {
        case SafetyReminderOutcome.notAvailable:
          return const SafetyReminderState.unavailable();
        case SafetyReminderOutcome.sessionExpired:
          _expireSession();
          rethrow;
        case SafetyReminderOutcome.offline || SafetyReminderOutcome.queued:
          final cached = await repository.cached(userId);
          if (cached == null) rethrow;
          return SafetyReminderState(
            reminder: cached,
            isStale: true,
            pendingCheckIn: pending,
          );
        default:
          rethrow;
      }
    }
  }

  void _listenForReconnect() {
    try {
      final subscription = ref
          .read(connectivitySignalProvider)
          .onChanged
          .listen((online) {
            if (online) unawaited(flushPendingCheckIn());
          }, onError: (Object _) {});
      ref.onDispose(subscription.cancel);
    } catch (_) {
      // No connectivity plugin (tests, desktop): resume and the next load
      // still send a queued check-in.
    }
  }

  /// Retries from an error, or reloads quietly over the current state.
  Future<void> refresh() async {
    final userId = _userId;
    final current = state.value;
    if (userId == null) return;
    if (current == null) {
      ref.invalidateSelf();
      await future.then<void>((_) {}, onError: (Object _) {});
      return;
    }
    // Never overwrite an optimistic state with a reply that predates it.
    if (current.isSaving || current.isCheckingIn) return;
    try {
      final reminder = await _repository.fetch(userId);
      if (!_isCurrent(userId)) return;
      _lastLoadedAt = _now();
      final latest = state.value ?? current;
      if (latest.isSaving || latest.isCheckingIn) return;
      state = AsyncData(
        latest.notAvailable
            ? SafetyReminderState(
                reminder: reminder,
                pendingCheckIn: latest.pendingCheckIn,
              )
            : latest.copyWith(reminder: reminder, isStale: false),
      );
    } catch (error) {
      if (!_isCurrent(userId)) return;
      switch (_failureOf(error)) {
        case SafetyReminderOutcome.notAvailable:
          state = const AsyncData(SafetyReminderState.unavailable());
        case SafetyReminderOutcome.sessionExpired:
          _expireSession();
        case SafetyReminderOutcome.offline || SafetyReminderOutcome.queued:
          final latest = state.value;
          if (latest?.reminder != null) {
            state = AsyncData(latest!.copyWith(isStale: true));
          }
        default:
          break; // Keep what is shown; the next refresh tries again.
      }
      return;
    }
    await flushPendingCheckIn();
  }

  /// Called when the app returns to the foreground: reloads at most every
  /// 30 seconds, and sends a queued check-in.
  Future<void> refreshOnResume() async {
    final last = _lastLoadedAt;
    if (last != null && _now().difference(last) < _resumeThrottle) {
      await flushPendingCheckIn();
      return;
    }
    await refresh();
  }

  static const _resumeThrottle = Duration(seconds: 30);

  /// Saves the settings with `PUT /safety-reminder`. The new settings show
  /// at once; on failure the previous ones come back.
  Future<SafetyReminderResult> save({
    required bool enabled,
    required ReminderInterval interval,
  }) async {
    final userId = _userId;
    final current = state.value;
    final previous = current?.reminder;
    if (userId == null || current == null || previous == null) {
      return _result(
        current?.notAvailable ?? false
            ? SafetyReminderOutcome.notAvailable
            : SafetyReminderOutcome.failed,
      );
    }
    if (current.isSaving) return _result(SafetyReminderOutcome.busy);

    state = AsyncData(
      current.copyWith(
        reminder: _optimisticSave(previous, enabled, interval),
        isSaving: true,
      ),
    );
    try {
      final saved = await _repository.update(
        userId,
        enabled: enabled,
        interval: interval,
      );
      if (_isCurrent(userId)) {
        state = AsyncData(
          state.requireValue.copyWith(
            reminder: saved,
            isSaving: false,
            isStale: false,
          ),
        );
      }
      return _result(SafetyReminderOutcome.saved);
    } catch (error) {
      final outcome = _failureOf(error);
      if (_isCurrent(userId)) {
        state = AsyncData(
          outcome == SafetyReminderOutcome.notAvailable
              ? const SafetyReminderState.unavailable()
              : state.requireValue.copyWith(
                  reminder: previous,
                  isSaving: false,
                ),
        );
        if (outcome == SafetyReminderOutcome.sessionExpired) _expireSession();
        // A timeout or server error may still have been applied: re-read.
        if (outcome == SafetyReminderOutcome.queued ||
            outcome == SafetyReminderOutcome.failed) {
          unawaited(refresh());
        }
      }
      // Settings are never queued: anything but "no connection" is a
      // plain failure.
      return _result(
        outcome == SafetyReminderOutcome.queued
            ? SafetyReminderOutcome.failed
            : outcome,
        error,
      );
    }
  }

  /// Mirrors the server's rules: enabling or a new interval starts a new
  /// cycle now; the same settings again change nothing; off clears it.
  /// Any save leaves a saved reminder (`configured: true`); when the
  /// backend does not send the flag it stays absent.
  SafetyReminder _optimisticSave(
    SafetyReminder previous,
    bool enabled,
    ReminderInterval interval,
  ) {
    bool? configured() => previous.configured == null ? null : true;
    if (!enabled) {
      return previous.copyWith(
        enabled: false,
        interval: interval,
        status: SafetyReminderStatus.off,
        configured: configured,
        nextCheckInAt: () => null,
      );
    }
    if (previous.enabled && previous.interval == interval) return previous;
    return previous.copyWith(
      enabled: true,
      interval: interval,
      status: SafetyReminderStatus.ok,
      configured: configured,
      nextCheckInAt: () => previous.serverNow(_now()).add(interval.duration),
    );
  }

  /// "I'm safe". A new press gets a new `check_in_uuid`; pressing again
  /// while a check-in is queued retries THAT one with its uuid.
  Future<SafetyReminderResult> checkIn() async {
    final current = state.value;
    if (current == null || current.reminder == null || _userId == null) {
      return _result(
        current?.notAvailable ?? false
            ? SafetyReminderOutcome.notAvailable
            : SafetyReminderOutcome.failed,
      );
    }
    if (current.isCheckingIn) return _result(SafetyReminderOutcome.busy);
    final pending =
        current.pendingCheckIn ??
        PendingCheckIn(uuid: generateUuidV4(), pressedAt: _now());
    return _send(pending);
  }

  /// Sends the queued check-in, if there is one and nothing is in flight.
  Future<void> flushPendingCheckIn() async {
    final current = state.value;
    final pending = current?.pendingCheckIn;
    if (current == null ||
        pending == null ||
        current.reminder == null ||
        current.isCheckingIn) {
      return;
    }
    await _send(pending);
  }

  void _flushSoon() {
    // After build has published its state.
    unawaited(
      future.then<void>((_) => flushPendingCheckIn(), onError: (Object _) {}),
    );
  }

  Future<SafetyReminderResult> _send(PendingCheckIn pending) async {
    final userId = _userId!;
    final current = state.requireValue;
    final previous = current.reminder!;
    final serverNow = previous.serverNow(_now());
    state = AsyncData(
      current.copyWith(
        reminder: previous.copyWith(
          status: SafetyReminderStatus.ok,
          lastCheckInAt: () => serverNow,
          nextCheckInAt: () => serverNow.add(previous.interval.duration),
          missedAlertSentAt: () => null,
        ),
        isCheckingIn: true,
        pendingCheckIn: () => pending,
      ),
    );
    try {
      final result = await _repository.sendCheckIn(userId, pending);
      if (_isCurrent(userId)) unawaited(_clearCheckInRing());
      if (_isCurrent(userId)) {
        state = AsyncData(
          state.requireValue.copyWith(
            reminder: result.reminder,
            isCheckingIn: false,
            isStale: false,
            pendingCheckIn: () => null,
          ),
        );
      }
      return _result(
        result.replayed
            ? SafetyReminderOutcome.alreadyCheckedIn
            : SafetyReminderOutcome.checkedIn,
      );
    } catch (error) {
      final outcome = _failureOf(error);
      if (!_isCurrent(userId)) return _result(outcome, error);
      final latest = state.requireValue;
      switch (outcome) {
        case SafetyReminderOutcome.offline:
        case SafetyReminderOutcome.queued:
          // Kept on the phone with its uuid; sent again later.
          state = AsyncData(
            latest.copyWith(reminder: previous, isCheckingIn: false),
          );
          return _result(SafetyReminderOutcome.queued);
        case SafetyReminderOutcome.notAvailable:
          await _repository.discardPending(userId);
          if (_isCurrent(userId)) {
            state = const AsyncData(SafetyReminderState.unavailable());
          }
        case SafetyReminderOutcome.sessionExpired:
          // Stays queued for this account; sent after signing in again.
          state = AsyncData(
            latest.copyWith(
              reminder: previous,
              isCheckingIn: false,
              pendingCheckIn: () => null,
            ),
          );
          _expireSession();
        case SafetyReminderOutcome.reminderOff:
          await _repository.discardPending(userId);
          if (_isCurrent(userId)) {
            state = AsyncData(
              state.requireValue.copyWith(
                reminder: previous.copyWith(
                  enabled: false,
                  status: SafetyReminderStatus.off,
                  nextCheckInAt: () => null,
                ),
                isCheckingIn: false,
                pendingCheckIn: () => null,
              ),
            );
            unawaited(refresh());
          }
        default:
          // Rejected for good (422 or another 4xx): this press is over.
          await _repository.discardPending(userId);
          if (_isCurrent(userId)) {
            state = AsyncData(
              state.requireValue.copyWith(
                reminder: previous,
                isCheckingIn: false,
                pendingCheckIn: () => null,
              ),
            );
          }
      }
      return _result(outcome, error);
    }
  }

  /// The check-in is recorded: stop the "check in now" ring on this phone.
  /// Best effort; it never affects the check-in.
  Future<void> _clearCheckInRing() async {
    try {
      await ref.read(localNotificationPresenterProvider).cancelCheckInRing();
    } catch (_) {}
  }

  bool _isCurrent(int userId) =>
      ref.mounted && _userId == userId && state.hasValue;

  void _expireSession() {
    final session = ref.read(authSessionProvider.notifier);
    // Not awaited: clearing the session rebuilds this provider.
    scheduleMicrotask(() => session.expireSession().ignore());
  }

  /// What an error means here. [SafetyReminderOutcome.offline]: nothing
  /// reached the server. [SafetyReminderOutcome.queued]: the server may or
  /// may not have processed it (timeout, `429`, `5xx`, an unreadable
  /// reply), which is safe to retry for a check-in (same uuid) but means
  /// "not saved" for settings.
  static SafetyReminderOutcome _failureOf(Object error) {
    return switch (error) {
      NetworkException() => SafetyReminderOutcome.offline,
      RequestTimeoutException() => SafetyReminderOutcome.queued,
      UnauthorizedException(statusCode: 401) =>
        SafetyReminderOutcome.sessionExpired,
      ValidationException() => SafetyReminderOutcome.invalid,
      ServerException(statusCode: 404) => SafetyReminderOutcome.notAvailable,
      ServerException(statusCode: 409) => SafetyReminderOutcome.reminderOff,
      ServerException(:final statusCode)
          when statusCode == null || statusCode == 429 || statusCode >= 500 =>
        SafetyReminderOutcome.queued,
      _ => SafetyReminderOutcome.failed,
    };
  }

  static SafetyReminderResult _result(
    SafetyReminderOutcome outcome, [
    Object? error,
  ]) =>
      (outcome: outcome, message: error is AppException ? error.message : null);
}

/// No automatic retry of a failed load: a `401` must not be repeated, and
/// Retry (Home card / screen), app resume and reconnect already reload.
final safetyReminderProvider =
    AsyncNotifierProvider<SafetyReminderController, SafetyReminderState>(
      SafetyReminderController.new,
      retry: (_, _) => null,
    );
