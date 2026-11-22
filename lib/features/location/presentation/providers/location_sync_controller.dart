import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../auth/presentation/providers/auth_session_state.dart';
import '../../../auth/presentation/providers/logout_hooks.dart';
import '../../data/location_queue_store.dart';
import '../../domain/location_update.dart';
import '../../domain/queued_location_event.dart';
import 'location_providers.dart';
import 'location_sync_state.dart';

/// What [LocationSyncController.capture] did with a fix.
enum CaptureResult {
  /// Persisted; it will be sent (now, or when the server is reachable).
  queued,

  /// Already queued (same `event_uuid`): nothing new stored.
  duplicate,

  /// The queue limit is reached: NOT stored (nothing evicted).
  queueFull,

  /// The database could not be written: NOT stored. One direct upload was
  /// tried instead, best effort.
  storageError,

  /// Nobody is signed in: dropped.
  noUser,
}

/// Phase 2 offline synchronisation: every location the tracking controller
/// accepts is written to the persistent queue FIRST, then sent; it leaves
/// the queue only after the server acknowledges it (HTTP 2xx).
///
///  * **One sync at a time.** Triggers (new event, network back, app
///    resumed, sign-in, retry timer) while a sync runs only schedule one
///    follow-up run.
///  * **Order.** Oldest `recorded_at` first, in batches of
///    [LocationSyncConfig.batchSize]; the newest fix is always sent last.
///    A lone fresh event uses the Phase 1 `POST /locations/update` (the
///    verified live path); backlogs use `POST /locations/batch`.
///  * **Idempotent retries.** Events keep the `event_uuid` and `recorded_at`
///    of their capture; a retry re-sends exactly the same values.
///  * **Failures.** Network / timeout / 5xx / unknown: retried with
///    exponential backoff + jitter, capped at [LocationSyncConfig.
///    maxRetryDelay]; network-back resets it. 429: waits `retry_after`.
///    413: halves the batch size. 422: the batch is split until the single
///    invalid event is isolated; that one is kept as `rejected`, never
///    silently deleted, never retried. 401: sync pauses (no repeated
///    requests) and the session ends; the queue stays with that user.
///  * **Accounts.** Events are stored with the capturing user's id and only
///    ever sent with that user's token. Explicit logout deletes the user's
///    unsent events (approved policy); a session expiry keeps them for that
///    same user's next sign-in on this phone.
///  * **Stop sharing** deletes unsent events at once ([discardForPrivacy];
///    approved policy).
///  * **Logs** are counts and categories only — never coordinates, tokens or
///    bodies.
///
/// Runs in the app's process: while the location foreground service keeps
/// it alive (screen locked, app in background) syncing continues. After a
/// force-stop, reboot or process kill, queued events wait until EYYE24 is
/// opened again and are then sent — nothing is lost, but nothing is sent
/// while Android keeps the app stopped.
class LocationSyncController extends Notifier<LocationSyncState> {
  bool _started = false;
  int? _userId;
  String? _deviceId;
  bool _deviceConfirmed = false;
  bool _authPaused = false;

  bool _running = false;
  bool _rerun = false;
  bool _rerunForced = false;

  int _failures = 0;
  DateTime? _notBefore;
  Timer? _retryTimer;
  int? _batchSize;
  StreamSubscription<bool>? _connectivity;
  AppLifecycleListener? _lifecycle;

  /// Bumped on account change, logout and discard: results of work started
  /// before are ignored.
  int _generation = 0;

  /// Set when the provider is disposed: every in-flight continuation stops
  /// (the generation is bumped too) instead of touching a dead Ref.
  bool _disposed = false;

  @override
  LocationSyncState build() {
    ref.onDispose(() {
      _disposed = true;
      _generation++;
      _retryTimer?.cancel();
      _connectivity?.cancel();
      _lifecycle?.dispose();
    });
    return const LocationSyncState();
  }

  /// Called once (by the tracking controller's start). Never throws.
  void start() {
    if (_started) return;
    _started = true;
    try {
      _lifecycle = AppLifecycleListener(onResume: () => unawaited(syncNow()));
    } catch (_) {}
    _connectivity = ref
        .read(connectivitySignalProvider)
        .onChanged
        .listen(_onConnectivity, onError: (Object _) {});
    ref.read(logoutHooksProvider).add(_onExplicitLogout);
    ref.listen<AuthSessionState>(
      authSessionProvider,
      (previous, next) => _onSession(next),
      fireImmediately: true,
    );
  }

  LocationQueueStore get _store => ref.read(locationQueueStoreProvider);
  LocationSyncConfig get _config => ref.read(locationSyncConfigProvider);
  DateTime _now() => ref.read(locationClockProvider)();

  void _onSession(AuthSessionState session) {
    final userId = session.user?.id;
    if (session.status == AuthSessionStatus.authenticated && userId != null) {
      if (userId == _userId && !_authPaused) return;
      _switchUser(userId);
      unawaited(_recover());
    } else if (session.status == AuthSessionStatus.unauthenticated) {
      // Session ended without an explicit logout (e.g. 401): the user's
      // events stay queued for their own next sign-in; nothing is sent.
      if (_userId != null) _switchUser(null);
    }
  }

  void _switchUser(int? userId) {
    _generation++;
    _retryTimer?.cancel();
    _userId = userId;
    _deviceConfirmed = false;
    _authPaused = false;
    _failures = 0;
    _notBefore = null;
    state = LocationSyncState(serverRefusals: state.serverRefusals);
  }

  /// After sign-in or an app restart: purge expired rejected events, count
  /// what survived, and send it.
  Future<void> _recover() async {
    final generation = _generation;
    try {
      final purged = await _store.purgeExpiredRejected(_now());
      if (generation != _generation) return;
      await _refreshCounts();
      AppLogger.info(
        'location_queue: recovered pending=${state.pendingCount} '
        'rejected=${state.rejectedCount} purged_rejected=$purged',
      );
    } catch (error) {
      _storageFailed('recover', error);
      return;
    }
    await syncNow();
  }

  /// Persists one accepted fix, then tries to send. Never blocks the GPS
  /// stream for longer than one local write.
  Future<CaptureResult> capture(LocationUpdate update) async {
    final userId = _userId;
    if (userId == null) return CaptureResult.noUser;
    final generation = _generation;
    final EnqueueResult result;
    try {
      result = await _store.enqueue(
        QueuedLocationEvent.capture(
          userId: userId,
          update: update,
          now: _now(),
        ),
      );
    } catch (error) {
      _storageFailed('enqueue', error);
      // Not stored: one direct attempt so a live location is not lost
      // while the phone is online. Its outcome is not retried.
      unawaited(
        ref
            .read(locationRemoteDataSourceProvider)
            .uploadLocation(update)
            .catchError((Object _) {}),
      );
      return CaptureResult.storageError;
    }
    if (generation != _generation) return CaptureResult.noUser;
    switch (result) {
      case EnqueueResult.full:
        AppLogger.warning(
          'location_queue: full limit=${LocationQueueStore.maxEventsPerUser} '
          '— new location not stored',
        );
        state = state.copyWith(storageIssue: StorageIssue.full);
        unawaited(syncNow());
        return CaptureResult.queueFull;
      case EnqueueResult.duplicate:
        return CaptureResult.duplicate;
      case EnqueueResult.stored:
        AppLogger.debug('location_queue: persisted');
        state = state.copyWith(
          pendingCount: state.pendingCount + 1,
          clearStorageIssue: true,
        );
        unawaited(syncNow());
        return CaptureResult.queued;
    }
  }

  /// Stop sharing (approved policy): delete every unsent event of the
  /// signed-in user on this phone, now. An upload already in flight may
  /// still complete; nothing further is sent.
  Future<void> discardForPrivacy() async {
    final userId = _userId;
    if (userId == null) return;
    _generation++;
    _retryTimer?.cancel();
    _failures = 0;
    _notBefore = null;
    try {
      final deleted = await _store.deleteForUser(userId);
      AppLogger.info('location_queue: discarded on stop count=$deleted');
    } catch (error) {
      _storageFailed('discard', error);
      return;
    }
    state = state.copyWith(
      phase: SyncPhase.idle,
      pendingCount: 0,
      rejectedCount: 0,
      clearNextRetry: true,
    );
  }

  /// Explicit logout (approved policy): the user's unsent events are
  /// deleted before the session ends.
  Future<void> _onExplicitLogout() async {
    final userId = _userId;
    if (userId == null) return;
    _generation++;
    _retryTimer?.cancel();
    try {
      final deleted = await _store.deleteForUser(userId);
      AppLogger.info('location_queue: deleted on logout count=$deleted');
    } catch (error) {
      _storageFailed('logout', error);
    }
  }

  void _onConnectivity(bool online) {
    if (!online) return;
    // Back online: don't wait out the backoff.
    _failures = 0;
    _notBefore = null;
    unawaited(syncNow(force: true));
  }

  /// Sends queued events until the queue is empty or an attempt fails.
  /// [force] ignores the retry backoff (network regained).
  Future<void> syncNow({bool force = false}) async {
    if (_userId == null || _authPaused) return;
    if (_running) {
      _rerun = true;
      _rerunForced = _rerunForced || force;
      return;
    }
    final notBefore = _notBefore;
    if (!force && notBefore != null && _now().isBefore(notBefore)) return;

    _running = true;
    final generation = _generation;
    try {
      await _drain(generation);
    } catch (error) {
      if (generation == _generation) _storageFailed('sync', error);
    } finally {
      _running = false;
      if (generation == _generation) {
        try {
          await _refreshCounts();
        } catch (_) {}
      }
      if (_rerun && !_disposed) {
        final forced = _rerunForced;
        _rerun = false;
        _rerunForced = false;
        unawaited(syncNow(force: forced));
      }
    }
  }

  Future<void> _drain(int generation) async {
    final userId = _userId!;
    final deviceId = _deviceId ??= await ref.read(locationDeviceIdProvider)();
    var announced = false;
    while (generation == _generation) {
      final batch = await _store.nextBatch(
        userId: userId,
        deviceId: deviceId,
        limit: _batchSize ?? _config.batchSize,
      );
      if (generation != _generation) return;
      if (batch.isEmpty) {
        state = state.copyWith(phase: SyncPhase.idle, clearNextRetry: true);
        return;
      }
      if (!_deviceConfirmed) {
        // The backend only accepts events from a registered, active device
        // (POST /devices/register, done by the push controller).
        final registered = await ref.read(ensureDeviceRegisteredProvider)();
        if (generation != _generation) return;
        if (!registered) {
          _scheduleRetry(batch, 'device_unregistered');
          return;
        }
        _deviceConfirmed = true;
      }
      if (!announced) {
        announced = true;
        state = state.copyWith(phase: SyncPhase.syncing);
        AppLogger.info('location_sync: started pending=${state.pendingCount}');
      }
      final progressed = await _send(batch, deviceId, generation);
      if (!progressed) return;
    }
  }

  /// Sends [batch]. True when the queue moved forward (acknowledged or
  /// isolated as rejected) and the loop may continue.
  Future<bool> _send(
    List<QueuedLocationEvent> batch,
    String deviceId,
    int generation,
  ) async {
    // Stop, logout or an account switch since this batch was read: send
    // nothing (another account's token may already be stored).
    if (generation != _generation) return false;
    final remote = ref.read(locationRemoteDataSourceProvider);
    final ids = [for (final e in batch) e.id!];
    final single = batch.length == 1 ? batch.single : null;
    final viaBatch =
        single == null ||
        _now().difference(single.recordedAt) >= _config.liveEventMaxAge;
    Object? failure;
    StackTrace? failureStack;
    try {
      if (viaBatch) {
        await remote.uploadBatch(
          deviceId: deviceId,
          events: [for (final e in batch) e.toUpdate()],
        );
      } else {
        await remote.uploadLocation(single.toUpdate());
      }
    } catch (error, stackTrace) {
      failure = error;
      failureStack = stackTrace;
    }
    // The session this request belonged to ended while it was in flight
    // (Stop, logout, account switch): its outcome — success or failure —
    // must not touch the new session's queue, backoff or counters.
    if (generation != _generation) return false;
    if (failure != null) {
      return _onSendFailure(
        failure,
        failureStack!,
        batch,
        ids,
        deviceId,
        generation,
        viaBatch: viaBatch,
      );
    }

    // Acknowledged: only now may the events leave the queue.
    await _store.deleteAcknowledged(ids);
    _failures = 0;
    _notBefore = null;
    _retryTimer?.cancel();
    final pending = max(0, state.pendingCount - ids.length);
    state = state.copyWith(
      phase: pending == 0 ? SyncPhase.idle : SyncPhase.syncing,
      pendingCount: pending,
      lastSuccessAt: _now(),
      clearNextRetry: true,
      // Acknowledged events freed room: a full queue can store again.
      clearStorageIssue: state.storageIssue == StorageIssue.full,
    );
    AppLogger.info(
      'location_sync: acknowledged count=${ids.length} pending=$pending',
    );
    return true;
  }

  Future<bool> _onSendFailure(
    Object failure,
    StackTrace stackTrace,
    List<QueuedLocationEvent> batch,
    List<int> ids,
    String deviceId,
    int generation, {
    required bool viaBatch,
  }) async {
    switch (failure) {
      case UnauthorizedException(statusCode: 401):
        await _guarded(() => _store.markAttempt(ids, 'auth_401', _now()));
        if (_disposed) return false;
        _authPaused = true;
        _retryTimer?.cancel();
        state = state.copyWith(
          phase: SyncPhase.authRequired,
          clearNextRetry: true,
        );
        AppLogger.warning('location_sync: auth expired — paused, pending kept');
        await ref.read(authSessionProvider.notifier).expireSession();
        return false;
      case UnauthorizedException(:final statusCode):
        _refused();
        _scheduleRetry(batch, 'forbidden_$statusCode');
        return false;
      case ValidationException():
        return _onInvalid(
          failure,
          batch,
          deviceId,
          generation,
          viaBatch: viaBatch,
        );
      case ServerException(statusCode: 413):
        if (batch.length > 1) {
          _batchSize = max(1, batch.length ~/ 2);
          AppLogger.info('location_sync: batch too large, size=$_batchSize');
          return true;
        }
        await _reject(ids, 'too_large');
        return true;
      case ServerException(statusCode: 429, :final retryAfterSeconds):
        _scheduleRetry(
          batch,
          'rate_limited',
          atLeast: Duration(seconds: retryAfterSeconds ?? 60),
        );
        return false;
      case ServerException(statusCode: 404):
        _refused();
        _scheduleRetry(batch, 'not_found');
        return false;
      case ServerException(:final statusCode):
        _scheduleRetry(batch, 'server_${statusCode ?? 'error'}');
        return false;
      case NetworkException():
        _scheduleRetry(batch, 'network');
        return false;
      case RequestTimeoutException():
        _scheduleRetry(batch, 'timeout');
        return false;
      case AppException():
        _scheduleRetry(batch, 'unknown');
        return false;
      default:
        Error.throwWithStackTrace(failure, stackTrace);
    }
  }

  /// A 422. Laravel names what failed (the app already parses `errors`):
  ///  * `device_id` — the whole request was refused (e.g. the device was
  ///    deactivated). Nothing is wrong with the events: keep them, re-check
  ///    the registration, retry with backoff.
  ///  * `locations` (top level, e.g. a max-items rule) — the batch is too
  ///    big: halve it.
  ///  * `locations.<index>.<field>` — exactly those events are invalid:
  ///    reject only them. Laravel validates before storing anything, so
  ///    the rest were not stored and stay pending.
  ///  * anything else / no detail — split the batch until the invalid
  ///    event stands alone (a lone event that still fails is rejected).
  Future<bool> _onInvalid(
    ValidationException failure,
    List<QueuedLocationEvent> batch,
    String deviceId,
    int generation, {
    required bool viaBatch,
  }) async {
    final keys = failure.fieldErrors.keys;
    if (keys.contains('device_id')) {
      _deviceConfirmed = false;
      _refused();
      _scheduleRetry(batch, 'device_rejected');
      return false;
    }
    if (viaBatch) {
      final itemKey = RegExp(r'^locations\.(\d+)(\.|$)');
      final invalid = <int>{
        for (final key in keys)
          if (itemKey.firstMatch(key) case final match?)
            int.parse(match.group(1)!),
      }.where((i) => i < batch.length).toSet();
      if (invalid.isNotEmpty) {
        await _reject([for (final i in invalid) batch[i].id!], 'validation');
        return true;
      }
      if (keys.contains('locations')) {
        if (batch.length > 1) {
          _batchSize = max(1, batch.length ~/ 2);
          AppLogger.info(
            'location_sync: batch refused as a whole, size=$_batchSize',
          );
          return true;
        }
        _refused();
        _scheduleRetry(batch, 'batch_rejected');
        return false;
      }
    }
    return _isolateInvalid(batch, deviceId, generation);
  }

  /// A 422 without usable detail: halve the batch until the invalid
  /// event(s) stand alone. Valid halves are acknowledged normally; a lone
  /// invalid event is kept as rejected (it would never be accepted, so it
  /// is not retried).
  Future<bool> _isolateInvalid(
    List<QueuedLocationEvent> batch,
    String deviceId,
    int generation,
  ) async {
    if (batch.length == 1) {
      await _reject([batch.single.id!], 'validation');
      return true;
    }
    final mid = batch.length ~/ 2;
    AppLogger.info(
      'location_sync: partial rejection — splitting ${batch.length} events',
    );
    for (final half in [batch.sublist(0, mid), batch.sublist(mid)]) {
      if (generation != _generation) return false;
      if (!await _send(half, deviceId, generation)) return false;
    }
    return true;
  }

  Future<void> _reject(List<int> ids, String reason) async {
    if (_disposed) return;
    await _store.markRejected(ids, reason, _now());
    if (_disposed) return;
    _refused();
    state = state.copyWith(
      pendingCount: max(0, state.pendingCount - ids.length),
      rejectedCount: state.rejectedCount + ids.length,
    );
    AppLogger.warning(
      'location_sync: permanently rejected count=${ids.length} '
      'reason=$reason (kept on device, not retried)',
    );
  }

  /// Exponential backoff with equal jitter: base × 2^(failures-1), capped,
  /// then a random 50-100% of it — phones that lost the network together
  /// don't retry in lockstep, and a dead server isn't hammered.
  void _scheduleRetry(
    List<QueuedLocationEvent> batch,
    String category, {
    Duration atLeast = Duration.zero,
  }) {
    if (_disposed) return;
    unawaited(
      _guarded(
        () => _store.markAttempt(
          [for (final e in batch) e.id!],
          category,
          _now(),
        ),
      ),
    );
    _failures++;
    final config = _config;
    final exponential = config.baseRetryDelay * pow(2, _failures - 1).toInt();
    final capped = exponential > config.maxRetryDelay
        ? config.maxRetryDelay
        : exponential;
    final jitter = 0.5 + ref.read(locationSyncRandomProvider).nextDouble() / 2;
    var delay = capped * jitter;
    if (delay < atLeast) delay = atLeast;
    final at = _now().add(delay);
    _notBefore = at;
    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () => unawaited(syncNow()));
    state = state.copyWith(phase: SyncPhase.waitingToRetry, nextRetryAt: at);
    AppLogger.info(
      'location_sync: retry scheduled reason=$category '
      'attempt=$_failures in=${delay.inSeconds}s',
    );
  }

  void _refused() {
    if (_disposed) return;
    state = state.copyWith(serverRefusals: state.serverRefusals + 1);
  }

  Future<void> _refreshCounts() async {
    final userId = _userId;
    if (userId == null || _disposed) return;
    final deviceId = _deviceId ??= await ref.read(locationDeviceIdProvider)();
    if (_disposed) return;
    final pending = await _store.pendingCount(
      userId: userId,
      deviceId: deviceId,
    );
    final rejected = await _store.rejectedCount(userId: userId);
    if (userId != _userId || _disposed) return;
    state = state.copyWith(pendingCount: pending, rejectedCount: rejected);
  }

  void _storageFailed(String operation, Object error) {
    if (_disposed) return;
    AppLogger.error(
      'location_queue: storage unavailable op=$operation '
      'type=${error.runtimeType}',
    );
    state = state.copyWith(storageIssue: StorageIssue.unavailable);
  }

  Future<void> _guarded(Future<void> Function() write) async {
    if (_disposed) return;
    try {
      await write();
    } catch (error) {
      _storageFailed('mark', error);
    }
  }
}

final locationSyncControllerProvider =
    NotifierProvider<LocationSyncController, LocationSyncState>(
      LocationSyncController.new,
    );
