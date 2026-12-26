import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/storage/local_store.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../auth/presentation/providers/auth_session_state.dart';
import '../../../auth/presentation/providers/logout_hooks.dart';
import '../../../location/domain/location_access.dart';
import '../../../location/domain/location_update.dart';
import '../../../location/domain/upload_policy.dart';
import '../../../location/presentation/providers/location_providers.dart';
import '../../domain/own_active_sos.dart';
import '../../domain/sos_alert.dart';
import '../../domain/sos_location_sharing.dart';
import 'own_active_sos_controller.dart';
import 'sos_api_providers.dart';
import 'sos_live_controllers.dart' show SosAlertKey;

/// How often an SOS position is sent: about every 20 s while moving and
/// every 60 s while still. A little under both, because fixes arrive about
/// every 10 s and one arriving early must not cost another 10 s. The same in
/// the background, unlike normal sharing: the server calls an SOS position
/// outdated after 2 minutes.
final sosUploadPolicyProvider = Provider<UploadPolicy>(
  (ref) => const UploadPolicy(
    foregroundInterval: Duration(seconds: 15),
    backgroundInterval: Duration(seconds: 15),
    stationaryInterval: Duration(seconds: 55),
  ),
);

@immutable
class SosLocationUploadState {
  const SosLocationUploadState({
    this.alerts = const {},
    this.access = LocationAccess.unknown,
  });

  /// Each of the user's own alerts that may still be active.
  final Map<SosAlertKey, SosSharingStatus> alerts;

  /// The last known location access of this phone.
  final LocationAccess access;

  @override
  bool operator ==(Object other) =>
      other is SosLocationUploadState &&
      other.access == access &&
      mapEquals(other.alerts, alerts);

  @override
  int get hashCode => Object.hash(access, alerts.length);
}

/// One alert's own upload: its address, timing and failures are never shared
/// with another alert.
class _AlertUpload {
  _AlertUpload(this.key, this.endsAt);

  final SosAlertKey key;

  /// When the sharing window ends.
  final DateTime endsAt;

  bool inFlight = false;

  /// The newest fix that arrived while one was being sent.
  DeviceFix? pending;

  SentFix? lastSent;
  DateTime? lastFixAt;
  DateTime? lastAttemptAt;
  DateTime? notBefore;

  /// Consecutive connection or server failures / refused positions.
  int failures = 0;
  int refused = 0;
  SosSharingStatus? problem;
}

/// Sends the phone's position to every active SOS the signed-in user raised
/// on this phone, app-wide (started from `main()`), whether or not normal
/// location sharing is on.
///
///  * Starts when the server has confirmed the alert is active
///    ([ownActiveSosProvider]), the sender has not stopped sharing, and the
///    [sosSharingWindow] is open. Never prompts for permission. A check that
///    is running or fails later does not stop it.
///  * Stops when the alert is over, on [stopSharing], when the window ends,
///    and on logout (before the token is revoked), session end or account
///    switch.
///  * Every alert gets its own request with its own `event_uuid`: the server
///    ignores a UUID it already has, whichever alert it was for.
///  * No queue: a position that could not be sent is dropped and the next
///    one is sent instead.
///  * Listens to the shared position stream next to normal sharing, which
///    it never starts, stops or changes. The foreground service can only be
///    started while the app is open (Android 12+).
class SosLocationUploadController extends Notifier<SosLocationUploadState> {
  static const _firstRetryDelay = Duration(seconds: 10);
  static const _maxRetryDelay = Duration(seconds: 60);
  static const _notRegisteredDelay = Duration(seconds: 60);
  static const _notFoundDelay = Duration(minutes: 5);
  static const _throttledDelay = Duration(seconds: 60);
  static const _refusedBeforeClockHint = 3;

  bool _started = false;
  bool _inForeground = true;
  AppLifecycleListener? _lifecycle;
  StreamSubscription<bool>? _network;

  int? _userId;

  /// Identifies the signed-in session; work started for an older one is
  /// dropped when it completes.
  int _generation = 0;

  /// The sender's choices have been read; nothing starts before that.
  bool _ready = false;
  List<OwnActiveSosEntry> _own = const [];
  final Map<SosAlertKey, SosSharingChoice> _choices = {};
  Future<void> _writes = Future.value();

  final Map<SosAlertKey, _AlertUpload> _uploads = {};

  /// Alerts the server said are over (409). They are never active again.
  final Set<SosAlertKey> _over = {};
  Timer? _windowTimer;

  StreamSubscription<DeviceFix>? _positions;
  LocationAccess _access = LocationAccess.unknown;

  /// The GPS source after the fused one was refused, as in normal sharing.
  bool _useLocationManager = false;
  Timer? _firstFixTimer;
  bool _restartedForNoFix = false;
  Timer? _reopenTimer;

  static String storageKey(int userId) => 'eyye24_local_sos_sharing_$userId';

  @override
  SosLocationUploadState build() {
    ref.onDispose(() {
      _lifecycle?.dispose();
      unawaited(_network?.cancel());
      _windowTimer?.cancel();
      _stopPositions();
    });
    return const SosLocationUploadState();
  }

  /// Called once from `main()`. Never throws.
  void start() {
    if (_started) return;
    _started = true;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _inForeground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _lifecycle = AppLifecycleListener(onStateChange: onLifecycleChanged);
    _network = ref
        .read(connectivitySignalProvider)
        .onChanged
        .listen(_onConnectivity, onError: (Object _) {});
    ref.read(logoutHooksProvider).add(_stopBeforeLogout);
    ref.listen<AuthSessionState>(
      authSessionProvider,
      (_, next) => _onSession(next),
      fireImmediately: true,
    );
    ref.listen<List<OwnActiveSosEntry>>(ownActiveSosProvider, _onOwnAlerts);
  }

  // -- The sender's choices ------------------------------------------------

  /// Stops sharing with one alert. The SOS stays active, and other alerts
  /// and normal sharing go on. Stays stopped until [resumeSharing].
  void stopSharing(SosAlertKey key) {
    final entry = _entry(key);
    if (entry == null) return;
    _choose(
      SosSharingChoice(
        familyId: key.familyId,
        sosId: key.sosId,
        windowStartedAt: _choices[key]?.windowStartedAt,
        stoppedByUser: true,
      ),
    );
  }

  /// Shares with one alert again, in a new window if the last one ended.
  void resumeSharing(SosAlertKey key) {
    final entry = _entry(key);
    if (entry == null) return;
    _choose(
      SosSharingChoice(
        familyId: key.familyId,
        sosId: key.sosId,
        windowStartedAt: _windowIsOpen(entry)
            ? _choices[key]?.windowStartedAt
            : _now(),
      ),
    );
    if (entry.check != OwnSosCheck.active) _recheckAlerts(force: true);
  }

  /// The sender opened their alert: starts a new window if the last one
  /// ended. Sharing the sender stopped stays stopped.
  void alertOpened(SosAlertKey key) {
    final entry = _entry(key);
    if (entry == null ||
        _choices[key]?.stoppedByUser == true ||
        _windowIsOpen(entry)) {
      return;
    }
    resumeSharing(key);
  }

  /// The user chose to share with their own active [alert] that this phone
  /// does not remember (raised on another phone, or before a logout or
  /// reinstall). Remembers it like one raised here.
  void shareFromThisPhone(SosAlert alert, {String? circleName}) {
    final userId = _userId;
    if (!_ready || userId == null || !alert.isActive) return;
    if (alert.triggeredBy != '$userId') return;
    ref
        .read(ownActiveSosProvider.notifier)
        .remember(alert, userId: userId, circleName: circleName);
    _own = ref.read(ownActiveSosProvider);
    resumeSharing((familyId: alert.familyId, sosId: alert.sosId));
  }

  /// After the user fixed something (permission, location, registration):
  /// checks access and stops waiting out earlier failures.
  Future<void> recheckAccess() async {
    for (final upload in _uploads.values) {
      upload.notBefore = null;
    }
    await _startPositions();
  }

  void _choose(SosSharingChoice choice) {
    _choices[choice.key] = choice;
    _saveChoices();
    _sync();
  }

  void _saveChoices() {
    final userId = _userId;
    if (userId == null) return;
    final store = ref.read(localStoreProvider);
    final key = storageKey(userId);
    final json = _choices.isEmpty
        ? null
        : jsonEncode({
            'alerts': [for (final choice in _choices.values) choice.toJson()],
          });
    // In order, so an older choice never overwrites a newer one.
    _writes = _writes.then(
      (_) => json == null ? store.delete(key) : store.write(key, json),
    );
  }

  // -- Session -------------------------------------------------------------

  void _onSession(AuthSessionState session) {
    final userId = session.user?.id;
    switch (session.status) {
      case AuthSessionStatus.authenticated when userId != null:
        if (userId == _userId) return;
        _reset(userId);
        unawaited(_restore(userId, _generation));
      case AuthSessionStatus.unauthenticated:
        if (_userId != null) _reset(null);
      default:
        break;
    }
  }

  void _reset(int? userId) {
    _generation++;
    _userId = userId;
    _ready = false;
    _own = const [];
    _choices.clear();
    _over.clear();
    _uploads.clear();
    _windowTimer?.cancel();
    _stopPositions();
    _restartedForNoFix = false;
    state = SosLocationUploadState(access: _access);
  }

  Future<void> _restore(int userId, int generation) async {
    await _writes;
    final raw = await ref.read(localStoreProvider).read(storageKey(userId));
    if (!ref.mounted || generation != _generation) return;
    if (raw != null) {
      try {
        final json = (jsonDecode(raw) as Map).cast<String, dynamic>();
        for (final item in json['alerts'] as List) {
          final choice = SosSharingChoice.fromJson(
            (item as Map).cast<String, dynamic>(),
          );
          _choices[choice.key] = choice;
        }
      } catch (_) {
        AppLogger.warning('Could not read the saved SOS sharing choices.');
      }
    }
    _ready = true;
    _own = ref.read(ownActiveSosProvider);
    _sync();
  }

  /// Logout hook: nothing is sent once the token is being revoked, and this
  /// account's choices leave the device.
  Future<void> _stopBeforeLogout() async {
    final userId = _userId;
    if (!ref.mounted || userId == null) return;
    _reset(null);
    final store = ref.read(localStoreProvider);
    _writes = _writes.then((_) => store.delete(storageKey(userId)));
    await _writes;
  }

  // -- Alerts --------------------------------------------------------------

  void _onOwnAlerts(
    List<OwnActiveSosEntry>? previous,
    List<OwnActiveSosEntry> next,
  ) {
    // Also empties when the session ends: the choices are kept then.
    if (!_ready || ref.read(authSessionProvider).user?.id != _userId) return;
    _own = next;
    final before = _choices.length;
    for (final entry in previous ?? const <OwnActiveSosEntry>[]) {
      if (_entry(entry.record.key) == null) _choices.remove(entry.record.key);
    }
    if (_choices.length != before) _saveChoices();
    _sync();
  }

  OwnActiveSosEntry? _entry(SosAlertKey key) {
    for (final entry in _own) {
      if (entry.record.key == key && entry.record.userId == _userId) {
        return entry;
      }
    }
    return null;
  }

  DateTime _windowEnd(OwnActiveSosEntry entry) =>
      (_choices[entry.record.key]?.windowStartedAt ?? entry.record.triggeredAt)
          .add(sosSharingWindow);

  bool _windowIsOpen(OwnActiveSosEntry entry) =>
      _now().isBefore(_windowEnd(entry));

  /// Starts and stops the uploads to match the alerts, the sender's choices
  /// and the time.
  void _sync() {
    if (!_ready) return;
    final wanted = <SosAlertKey, OwnActiveSosEntry>{
      if (ref.read(sosLocationRemoteDataSourceProvider) != null)
        for (final entry in _own)
          if (entry.record.userId == _userId &&
              !_over.contains(entry.record.key) &&
              _choices[entry.record.key]?.stoppedByUser != true &&
              _windowIsOpen(entry))
            entry.record.key: entry,
    };
    _uploads.removeWhere((key, _) => !wanted.containsKey(key));
    for (final MapEntry(:key, value: entry) in wanted.entries) {
      if (entry.check == OwnSosCheck.active) {
        _uploads.putIfAbsent(key, () => _AlertUpload(key, _windowEnd(entry)));
      }
    }

    _windowTimer?.cancel();
    _windowTimer = null;
    if (_uploads.isEmpty) {
      _stopPositions();
    } else {
      final end = _uploads.values
          .map((upload) => upload.endsAt)
          .reduce((a, b) => a.isBefore(b) ? a : b);
      _windowTimer = Timer(end.difference(_now()), _sync);
      if (_positions == null) unawaited(_startPositions());
    }
    _publish();
  }

  void _recheckAlerts({bool force = false}) =>
      unawaited(ref.read(ownActiveSosProvider.notifier).recheck(force: force));

  /// Public for tests; wired to [AppLifecycleListener] by [start].
  void onLifecycleChanged(AppLifecycleState lifecycle) {
    final foreground = lifecycle == AppLifecycleState.resumed;
    if (foreground == _inForeground) return;
    _inForeground = foreground;
    if (!foreground || !_ready || _own.isEmpty) return;
    _sync();
    unawaited(_startPositions());
    _recheckAlerts();
  }

  void _onConnectivity(bool online) {
    if (!online || !_ready) return;
    for (final upload in _uploads.values) {
      if (upload.failures == 0) continue; // Waiting for another reason.
      upload
        ..failures = 0
        ..notBefore = null;
    }
    if (_own.any((entry) => entry.check != OwnSosCheck.active)) {
      _recheckAlerts(force: true);
    }
  }

  // -- Positions -----------------------------------------------------------

  /// Opens the position stream if an upload needs it and the phone allows
  /// it; closes it when access is gone.
  Future<void> _startPositions() async {
    if (_uploads.isEmpty) return;
    final generation = _generation;
    final access = await ref.read(deviceLocationServiceProvider).checkAccess();
    if (!ref.mounted || generation != _generation) return;
    _access = access;
    if (!access.isGranted) {
      _stopPositions();
    } else if (_uploads.isNotEmpty && _positions == null && _inForeground) {
      _listen(generation);
    }
    _publish();
  }

  void _listen(int generation) {
    _reopenTimer?.cancel();
    _reopenTimer = null;
    try {
      _positions = ref
          .read(deviceLocationServiceProvider)
          .watchPositions(useLocationManager: _useLocationManager)
          .listen(
            _onFix,
            onError: (Object error) => _onPositionError(error, generation),
          );
    } catch (error, stackTrace) {
      AppLogger.error('Could not start SOS location.', error, stackTrace);
      _reopenLater();
      return;
    }
    // geolocator can silently deliver nothing just after launch (see
    // LocationTrackingController): listen again once.
    _firstFixTimer?.cancel();
    _firstFixTimer = Timer(ref.read(firstFixTimeoutProvider), () {
      _firstFixTimer = null;
      if (_restartedForNoFix || !_inForeground) return;
      _restartedForNoFix = true;
      _stopPositions();
      _listen(generation);
    });
  }

  void _stopPositions() {
    _firstFixTimer?.cancel();
    _firstFixTimer = null;
    _reopenTimer?.cancel();
    _reopenTimer = null;
    final positions = _positions;
    _positions = null;
    if (positions != null) unawaited(positions.cancel());
  }

  void _reopenLater() {
    _reopenTimer?.cancel();
    _reopenTimer = Timer(_firstRetryDelay, () => unawaited(_startPositions()));
  }

  /// An error ends the shared stream for every listener, so this always
  /// listens again: at once, or on return to the app when it can't yet.
  void _onPositionError(Object error, int generation) {
    if (generation != _generation) return;
    _stopPositions();
    if (error is! LocationAccessLostException) {
      AppLogger.error('SOS location updates stopped.', error);
      _reopenLater();
      _publish();
      return;
    }
    if (error.status == LocationAccessStatus.serviceDisabled) {
      unawaited(_onServiceDisabledReported(generation));
      return;
    }
    _access = LocationAccess(error.status);
    _publish();
  }

  /// "Disabled" is also reported when only the fused source is refused
  /// although location is on: then the GPS source is used, as in
  /// LocationTrackingController.
  Future<void> _onServiceDisabledReported(int generation) async {
    final access = await ref.read(deviceLocationServiceProvider).checkAccess();
    if (!ref.mounted || generation != _generation) return;
    _access = access;
    if (access.isGranted) {
      if (!_useLocationManager) {
        _useLocationManager = true;
        await _startPositions();
        return;
      }
      _access = LocationAccess(
        LocationAccessStatus.settingsBlocked,
        precise: access.precise,
      );
    }
    _publish();
  }

  void _onFix(DeviceFix fix) {
    _firstFixTimer?.cancel();
    _firstFixTimer = null;
    _restartedForNoFix = false;
    if (fix.isMocked && !ref.read(allowMockLocationsProvider)) {
      AppLogger.warning('Ignored a location from a mock-location provider.');
      return;
    }
    if (_uploads.values.any((upload) => !_now().isBefore(upload.endsAt))) {
      _sync(); // Timers don't run while the phone sleeps.
    }
    for (final upload in List.of(_uploads.values)) {
      _offer(upload, fix);
    }
  }

  // -- Sending -------------------------------------------------------------

  void _offer(_AlertUpload upload, DeviceFix fix) {
    if (!identical(_uploads[upload.key], upload)) return;
    if (upload.inFlight) {
      upload.pending = fix;
      return;
    }
    final now = _now();
    final attempted = upload.lastAttemptAt;
    if (attempted != null && now.isBefore(attempted)) {
      // The phone's clock was set back: times from before mean nothing.
      upload
        ..notBefore = null
        ..lastSent = null
        ..lastFixAt = null;
    }
    final last = upload.lastFixAt;
    if (last != null && !fix.timestamp.isAfter(last)) return;
    final send = ref
        .read(sosUploadPolicyProvider)
        .shouldUpload(
          last: upload.lastSent,
          latitude: fix.latitude,
          longitude: fix.longitude,
          accuracy: fix.accuracy,
          now: now,
          inForeground: _inForeground,
          notBefore: upload.notBefore,
        );
    if (send) unawaited(_send(upload, fix, _generation));
  }

  Future<void> _send(_AlertUpload upload, DeviceFix fix, int generation) async {
    final remote = ref.read(sosLocationRemoteDataSourceProvider);
    if (remote == null) return;
    bool current() =>
        ref.mounted &&
        generation == _generation &&
        ref.read(authSessionProvider).user?.id == _userId &&
        identical(_uploads[upload.key], upload);

    final startedAt = _now();
    upload
      ..inFlight = true
      ..lastAttemptAt = startedAt;
    try {
      final deviceId = await ref.read(locationDeviceIdProvider)();
      if (!current()) return;
      final update = LocationUpdate(
        deviceId: deviceId,
        eventUuid: newEventUuid(),
        latitude: fix.latitude,
        longitude: fix.longitude,
        accuracy: fix.accuracy,
        recordedAt: fix.timestamp,
      );
      // Only the coordinates: the server judges the time, since this
      // phone's own clock may be the one that is wrong.
      final invalid = update.validate(now: fix.timestamp);
      if (invalid != null) {
        AppLogger.warning('Skipped an invalid SOS location: $invalid.');
        return;
      }
      await remote.uploadPoint(
        familyId: upload.key.familyId,
        sosId: upload.key.sosId,
        update: update,
      );
      if (!current()) return;
      upload
        ..lastSent = SentFix(
          latitude: fix.latitude,
          longitude: fix.longitude,
          sentAt: startedAt,
        )
        ..lastFixAt = fix.timestamp
        ..notBefore = null
        ..failures = 0
        ..refused = 0
        ..problem = null;
    } catch (error) {
      if (ref.mounted && generation == _generation) {
        await _onSendError(upload, error, current);
      }
    } finally {
      upload.inFlight = false;
      final pending = upload.pending;
      upload.pending = null;
      if (current()) {
        _publish();
        if (pending != null) _offer(upload, pending);
      }
    }
  }

  Future<void> _onSendError(
    _AlertUpload upload,
    Object error,
    bool Function() current,
  ) async {
    if (error is UnauthorizedException && error.statusCode == 401) {
      // The session listener stops everything; the alert stays saved for
      // this account's next sign-in.
      try {
        await ref.read(authSessionProvider.notifier).expireSession();
      } catch (_) {}
      return;
    }
    if (!current()) return;
    void waitFor(Duration delay) => upload.notBefore = _now().add(delay);
    Future<void> recheck() =>
        ref.read(ownActiveSosProvider.notifier).recheck(force: true);

    final failures = upload.failures;
    upload.failures = 0; // Only for the connection and server errors below.
    switch (error) {
      case ServerException(statusCode: 409):
        _over.add(upload.key);
        _sync();
        await recheck();
      case UnauthorizedException():
        // No longer a member, or a phone the server does not know.
        waitFor(_notRegisteredDelay);
        await recheck();
        if (!current()) return;
        upload.problem = _entry(upload.key)?.check == OwnSosCheck.active
            ? SosSharingStatus.deviceNotRegistered
            : SosSharingStatus.cannotSend;
      case ServerException(statusCode: 404):
        waitFor(_notFoundDelay);
        upload.problem = SosSharingStatus.cannotSend;
        await recheck();
      case ServerException(statusCode: 429, :final retryAfterSeconds):
        waitFor(
          retryAfterSeconds == null
              ? _throttledDelay
              : Duration(seconds: retryAfterSeconds),
        );
        upload.problem = SosSharingStatus.cannotSend;
      case ValidationException():
        // Dropped; the next position gets its usual turn.
        waitFor(ref.read(sosUploadPolicyProvider).foregroundInterval);
        if (++upload.refused >= _refusedBeforeClockHint) {
          upload.problem = SosSharingStatus.checkClock;
        }
      default:
        final delay = _firstRetryDelay * (1 << failures.clamp(0, 3));
        upload.failures = failures + 1;
        waitFor(delay < _maxRetryDelay ? delay : _maxRetryDelay);
        upload.problem = SosSharingStatus.cannotSend;
    }
  }

  // -- State ---------------------------------------------------------------

  void _publish() {
    final next = SosLocationUploadState(
      access: _access,
      alerts: {
        for (final entry in _own)
          if (entry.record.userId == _userId &&
              !_over.contains(entry.record.key))
            entry.record.key: _statusOf(entry),
      },
    );
    if (next != state) state = next;
  }

  SosSharingStatus _statusOf(OwnActiveSosEntry entry) {
    if (_choices[entry.record.key]?.stoppedByUser == true) {
      return SosSharingStatus.stoppedByUser;
    }
    if (!_windowIsOpen(entry)) return SosSharingStatus.windowEnded;
    final upload = _uploads[entry.record.key];
    if (upload == null) return SosSharingStatus.waiting;
    if (_positions == null) {
      return switch (_access.status) {
        LocationAccessStatus.denied ||
        LocationAccessStatus.deniedForever => SosSharingStatus.permissionDenied,
        LocationAccessStatus.serviceDisabled => SosSharingStatus.locationOff,
        LocationAccessStatus.settingsBlocked =>
          SosSharingStatus.settingsBlocked,
        LocationAccessStatus.granted ||
        LocationAccessStatus.unavailable => SosSharingStatus.waiting,
      };
    }
    return upload.problem ??
        (upload.lastSent == null
            ? SosSharingStatus.starting
            : SosSharingStatus.sharing);
  }

  DateTime _now() => ref.read(locationClockProvider)();
}

final sosLocationUploadProvider =
    NotifierProvider<SosLocationUploadController, SosLocationUploadState>(
      SosLocationUploadController.new,
    );
