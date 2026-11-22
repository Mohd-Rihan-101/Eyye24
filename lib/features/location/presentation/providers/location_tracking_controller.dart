import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/storage/local_store.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../auth/presentation/providers/auth_error_mapper.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../auth/presentation/providers/auth_session_state.dart';
import '../../../auth/presentation/providers/logout_hooks.dart';
import '../../domain/location_access.dart';
import '../../domain/location_tracking_status.dart';
import '../../domain/location_update.dart';
import '../../domain/upload_policy.dart';
import 'location_providers.dart';
import 'location_sync_controller.dart';
import 'location_tracking_state.dart';

/// Owns live location sharing for the signed-in user, app-wide (started from
/// `main()`, like push notifications), so it keeps running whichever screen
/// is open — or none, with the screen locked.
///
///  * **Consent first.** Nothing is requested or sent until the user turns
///    sharing on ([enable]). The choice is remembered per user on this
///    installation; after an app restart tracking resumes only when that
///    choice is set AND the backend still reports `tracking_enabled`.
///  * **Server is the source of truth.** [enable] sends
///    `PATCH /locations/me/status` first and starts the device stream only
///    once the backend accepted it; a rejection never shows as "on".
///  * **Stop always stops.** [disable] cancels the stream (and its
///    foreground service) immediately, then tells the backend; if that call
///    fails, sharing is still off on this device and the error says so.
///  * **One stream.** A single subscription; uploads are serialized, so
///    several listeners or overlapping fixes can't produce duplicate posts.
///  * **Adaptive uploads** ([UploadPolicy]): ~12 s moving in the
///    foreground, ~45 s in the background, a heartbeat when stationary.
///    No offline queue (Phase 2): a failed upload is not retried; the next
///    fix is sent once the connection is back.
///  * Losing permission / GPS while tracking pauses it; returning to the
///    app re-checks and resumes. Logout stops it before the token is
///    revoked.
///
/// Android can still stop tracking: force-stop, swiping the app away on
/// some devices, OEM battery savers, reboot. It is not guaranteed 24/7.
class LocationTrackingController extends Notifier<LocationTrackingState> {
  StreamSubscription<DeviceFix>? _subscription;
  AppLifecycleListener? _lifecycle;
  bool _started = false;
  bool _inForeground = true;

  int? _userId;
  String? _deviceId;

  /// The last fix handed to the offline queue — what [UploadPolicy] spaces
  /// new fixes against. Sending, retrying and the device-registration check
  /// are the [LocationSyncController]'s job (Phase 2).
  SentFix? _lastSent;
  bool _capturing = false;
  DeviceFix? _pending;
  DateTime? _statusFetchedAt;
  ProviderSubscription<int>? _refusals;

  /// geolocator silently delivers nothing when the stream is listened to
  /// before its Android service is bound (StreamHandlerImpl.onListen logs
  /// "has not started correctly" and returns). This restarts the stream once
  /// when no fix arrives in time, then says so instead of showing "sharing".
  Timer? _firstFixTimer;
  bool _restartedForNoFix = false;

  /// Positions come from the LocationManager (GPS) source instead of the
  /// fused provider, after Play services refused the fused one although
  /// location was on (see [_onServiceDisabledReported]). Kept for the rest
  /// of the process: it is still real GPS.
  bool _useLocationManager = false;

  /// Identifies the signed-in session; work started for an older one is
  /// dropped when it completes.
  int _generation = 0;

  static String _consentKey(int userId) => 'eyye24_location_consent_$userId';

  @override
  LocationTrackingState build() {
    ref.onDispose(() {
      _subscription?.cancel();
      _subscription = null;
      _firstFixTimer?.cancel();
      _lifecycle?.dispose();
      _refusals?.close();
    });
    return const LocationTrackingState();
  }

  /// Called once from `main()`. Never throws.
  void start() {
    if (_started) return;
    _started = true;
    // Not every launch is in the foreground; until the platform reports a
    // state, assume it is (the first "resumed" event corrects it).
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _inForeground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    try {
      _lifecycle = AppLifecycleListener(onStateChange: onLifecycleChanged);
    } catch (error, stackTrace) {
      AppLogger.error(
        'Could not observe the app lifecycle.',
        error,
        stackTrace,
      );
    }
    ref.read(logoutHooksProvider).add(stopBeforeLogout);
    // The offline queue follows the same session; started here so the two
    // can never run apart. Its logout hook runs after stopBeforeLogout.
    ref.read(locationSyncControllerProvider.notifier).start();
    // The server refusing uploads (403/404/422) may mean tracking was
    // turned off elsewhere: re-read the status; reconcile stops the stream
    // if the server now says off.
    _refusals = ref.listen<int>(
      locationSyncControllerProvider.select((s) => s.serverRefusals),
      (previous, next) {
        if (previous != null && next > previous) unawaited(refreshStatus());
      },
    );
    ref.listen<AuthSessionState>(
      authSessionProvider,
      (previous, next) => _onSession(next),
      fireImmediately: true,
    );
  }

  void _onSession(AuthSessionState session) {
    final userId = session.user?.id;
    switch (session.status) {
      case AuthSessionStatus.authenticated when userId != null:
        if (userId == _userId) return;
        _resetForUser(userId);
        unawaited(_onSignedIn(userId, _generation));
      case AuthSessionStatus.unauthenticated:
        if (_userId == null) return;
        _resetForUser(null);
      default:
        break;
    }
  }

  void _resetForUser(int? userId) {
    _generation++;
    _stopStream();
    _userId = userId;
    _lastSent = null;
    _pending = null;
    _statusFetchedAt = null;
    state = const LocationTrackingState();
  }

  Future<void> _onSignedIn(int userId, int generation) async {
    final consent = await ref
        .read(localStoreProvider)
        .read(_consentKey(userId));
    if (generation != _generation) return;
    state = state.copyWith(consentedOnThisDevice: consent == 'true');
    await refreshStatus();
  }

  /// `GET /locations/me/status`, then starts or stops the stream to match.
  Future<void> refreshStatus() async {
    if (_userId == null) return;
    final generation = _generation;
    state = state.copyWith(isLoadingStatus: true, clearStatusError: true);
    try {
      final status = await ref
          .read(locationRemoteDataSourceProvider)
          .fetchMyStatus();
      if (generation != _generation) return;
      _statusFetchedAt = _now();
      // Tracking switched off on the server while this phone was sharing:
      // a Stop made elsewhere (another device, the web). The approved Stop
      // policy applies — unsent locations are discarded, never uploaded
      // later. Only an explicit `false` counts, never a missing field.
      if (status.trackingEnabled == false && state.consentedOnThisDevice) {
        unawaited(
          ref.read(locationSyncControllerProvider.notifier).discardForPrivacy(),
        );
      }
      state = state.copyWith(server: status, isLoadingStatus: false);
    } catch (error) {
      if (generation != _generation) return;
      if (await _expireOn401(error)) return;
      state = state.copyWith(
        isLoadingStatus: false,
        statusError: describeAuthError(
          error,
          fallback: 'Could not load your location sharing status.',
        ),
      );
    }
    await _reconcile();
  }

  /// Turns sharing on: permission, device registration, then the backend,
  /// and only then the device stream.
  Future<TrackingActionResult> enable() async {
    final userId = _userId;
    if (userId == null || state.isBusy) return TrackingActionResult.ignored;
    final generation = _generation;
    state = state.copyWith(isBusy: true, clearActionError: true);

    TrackingActionResult finish(TrackingActionResult result, [String? error]) {
      if (generation == _generation) {
        state = state.copyWith(isBusy: false, actionError: error);
      }
      return result;
    }

    final access = await ref
        .read(deviceLocationServiceProvider)
        .requestAccess();
    if (generation != _generation) return TrackingActionResult.ignored;
    state = state.copyWith(access: access);
    switch (access.status) {
      case LocationAccessStatus.granted:
        break;
      case LocationAccessStatus.serviceDisabled:
        return finish(TrackingActionResult.serviceDisabled);
      case LocationAccessStatus.deniedForever:
        return finish(TrackingActionResult.permissionDeniedForever);
      case LocationAccessStatus.denied:
      case LocationAccessStatus.unavailable:
        return finish(TrackingActionResult.permissionDenied);
      case LocationAccessStatus.settingsBlocked:
        // Never returned by requestAccess; the stream reports it.
        break;
    }

    if (!await ref.read(ensureDeviceRegisteredProvider)()) {
      return finish(
        TrackingActionResult.deviceNotRegistered,
        'This phone is not registered with EYYE24 yet, so its location '
        'cannot be shared. Check your connection and try again.',
      );
    }
    if (generation != _generation) return TrackingActionResult.ignored;

    try {
      final current = await _currentServerStatus();
      final updated = await ref
          .read(locationRemoteDataSourceProvider)
          .updateMyStatus(
            trackingEnabled: true,
            // Left exactly as the backend has them: turning tracking on
            // does not silently change who can see it. A flag the server
            // did not report is omitted, never guessed.
            sharingEnabled: current.sharingEnabled,
            historyEnabled: current.historyEnabled,
          );
      final confirmed =
          updated ??
          await ref.read(locationRemoteDataSourceProvider).fetchMyStatus();
      if (generation != _generation) return TrackingActionResult.ignored;
      state = state.copyWith(server: confirmed);
      if (!confirmed.isTracking) {
        return finish(
          TrackingActionResult.failed,
          'The server did not turn location sharing on. Please try again.',
        );
      }
    } catch (error) {
      if (await _expireOn401(error)) return TrackingActionResult.ignored;
      return finish(
        TrackingActionResult.failed,
        describeAuthError(
          error,
          fallback: 'Could not turn on location sharing. Please try again.',
        ),
      );
    }

    await ref.read(localStoreProvider).write(_consentKey(userId), 'true');
    if (generation != _generation) return TrackingActionResult.ignored;
    state = state.copyWith(consentedOnThisDevice: true);
    _startStream();
    return finish(TrackingActionResult.success);
  }

  /// Stops sharing: the device stream first (immediately, whatever the
  /// backend says), then — approved privacy policy — every unsent queued
  /// location is deleted from this phone, then `PATCH /locations/me/status`.
  Future<TrackingActionResult> disable() async {
    final userId = _userId;
    if (userId == null || state.isBusy) return TrackingActionResult.ignored;
    final generation = _generation;
    _stopStream();
    unawaited(
      ref.read(locationSyncControllerProvider.notifier).discardForPrivacy(),
    );
    state = state.copyWith(
      isBusy: true,
      isRunning: false,
      consentedOnThisDevice: false,
      clearActionError: true,
      clearUploadError: true,
    );
    await ref.read(localStoreProvider).delete(_consentKey(userId));
    try {
      final current = await _currentServerStatus();
      final updated = await ref
          .read(locationRemoteDataSourceProvider)
          .updateMyStatus(
            trackingEnabled: false,
            sharingEnabled: current.sharingEnabled,
            historyEnabled: current.historyEnabled,
          );
      final confirmed =
          updated ??
          await ref.read(locationRemoteDataSourceProvider).fetchMyStatus();
      if (generation != _generation) return TrackingActionResult.ignored;
      state = state.copyWith(server: confirmed, isBusy: false);
      return TrackingActionResult.success;
    } catch (error) {
      if (await _expireOn401(error)) return TrackingActionResult.ignored;
      if (generation != _generation) return TrackingActionResult.ignored;
      state = state.copyWith(
        isBusy: false,
        actionError:
            'Sharing is stopped on this phone, but the server could not be '
            'updated: ${describeAuthError(error, fallback: 'please try again.')}',
      );
      return TrackingActionResult.failed;
    }
  }

  /// Re-checks permission / GPS (e.g. after returning from system settings).
  Future<void> recheckAccess() => _reconcile();

  Future<bool> openAppSettings() =>
      ref.read(deviceLocationServiceProvider).openAppSettings();

  Future<bool> openLocationSettings() =>
      ref.read(deviceLocationServiceProvider).openLocationSettings();

  /// Logout hook: stop sending before the bearer token is revoked. The
  /// account's `tracking_enabled` is left as it is.
  Future<void> stopBeforeLogout() async {
    _generation++;
    _stopStream();
    state = state.copyWith(isRunning: false);
  }

  /// Public for tests; wired to [AppLifecycleListener] by [start].
  void onLifecycleChanged(AppLifecycleState lifecycle) {
    final foreground = lifecycle == AppLifecycleState.resumed;
    if (foreground == _inForeground) return;
    _inForeground = foreground;
    if (!foreground || _userId == null) return;
    final fetched = _statusFetchedAt;
    if (fetched == null || _now().difference(fetched) > _statusMaxAge) {
      unawaited(refreshStatus());
    } else {
      unawaited(_reconcile());
    }
  }

  static const _statusMaxAge = Duration(minutes: 1);

  /// Always re-read right before a PATCH: the body carries all three flags,
  /// and a cached `sharing_enabled` / `history_enabled` may be stale (e.g.
  /// just changed from the sharing switch), which would write it back.
  Future<LocationTrackingStatus> _currentServerStatus() =>
      ref.read(locationRemoteDataSourceProvider).fetchMyStatus();

  /// Starts or stops the stream to match consent, server status and access.
  Future<void> _reconcile() async {
    final generation = _generation;
    final access = await ref.read(deviceLocationServiceProvider).checkAccess();
    if (generation != _generation) return;
    state = state.copyWith(access: access);

    // Resume needs this device's consent and a backend that has not said
    // "off". An unknown status (offline at launch) does not stop a session
    // the user started here: uploads are rejected if it was turned off.
    final serverOff = state.server != null && !state.serverTrackingEnabled;
    final wanted = _userId != null && state.consentedOnThisDevice && !serverOff;
    if (!wanted || !access.isGranted) {
      _stopStream();
      state = state.copyWith(isRunning: false);
      return;
    }
    // A location foreground service may only be started while the app is
    // visible (Android 12+); a background reconcile waits for resume.
    if (_subscription == null && _inForeground) _startStream();
  }

  void _startStream() {
    if (_subscription != null) return;
    final generation = _generation;
    try {
      _subscription = ref
          .read(deviceLocationServiceProvider)
          .watchPositions(useLocationManager: _useLocationManager)
          .listen(
            (fix) => _onFix(fix, generation),
            onError: (Object error) => _onStreamError(error, generation),
            cancelOnError: false,
          );
      state = state.copyWith(isRunning: true, clearUploadError: true);
      _armFirstFixWatchdog(generation);
    } catch (error, stackTrace) {
      AppLogger.error('Could not start location updates.', error, stackTrace);
      _subscription = null;
      state = state.copyWith(
        isRunning: false,
        uploadError: 'Location updates could not be started on this phone.',
      );
    }
  }

  void _armFirstFixWatchdog(int generation) {
    _firstFixTimer?.cancel();
    _firstFixTimer = Timer(ref.read(firstFixTimeoutProvider), () {
      _firstFixTimer = null;
      if (generation != _generation || _subscription == null) return;
      if (!_restartedForNoFix && _inForeground) {
        AppLogger.warning('No location fix yet; restarting location updates.');
        _restartedForNoFix = true;
        _stopStream();
        _startStream();
        return;
      }
      state = state.copyWith(
        uploadError:
            'No location has been received from this phone yet. Check that '
            'location is on, or stop and start sharing again.',
      );
    });
  }

  void _stopStream() {
    _firstFixTimer?.cancel();
    _firstFixTimer = null;
    final subscription = _subscription;
    _subscription = null;
    _pending = null;
    if (subscription != null) unawaited(subscription.cancel());
  }

  void _onStreamError(Object error, int generation) {
    if (generation != _generation) return;
    _stopStream();
    if (error is LocationAccessLostException &&
        error.status == LocationAccessStatus.serviceDisabled) {
      unawaited(_onServiceDisabledReported(generation));
      return;
    }
    if (error is LocationAccessLostException) {
      state = state.copyWith(
        isRunning: false,
        access: LocationAccess(error.status),
      );
      return;
    }
    AppLogger.error('Location updates stopped.', error);
    state = state.copyWith(
      isRunning: false,
      uploadError: 'Location updates stopped unexpectedly.',
    );
  }

  /// geolocator reports "location services disabled" both when they really
  /// are off AND when Google Play services' location-settings check refuses
  /// the fused provider (e.g. "Google Location Accuracy" off — seen on the
  /// Pixel_6 emulator with GPS on). The device is asked which it is; the
  /// second case retries once on the LocationManager (GPS) source, which
  /// does not need that check, before giving up with an accurate status.
  Future<void> _onServiceDisabledReported(int generation) async {
    final access = await ref.read(deviceLocationServiceProvider).checkAccess();
    if (generation != _generation) return;
    if (!access.isGranted) {
      // Really off (or permission gone): say exactly that.
      state = state.copyWith(isRunning: false, access: access);
      return;
    }
    if (!_useLocationManager && _inForeground) {
      AppLogger.warning(
        'Fused location refused although location is on; retrying with the '
        'GPS LocationManager source.',
      );
      _useLocationManager = true;
      _startStream();
      return;
    }
    state = state.copyWith(
      isRunning: false,
      access: LocationAccess(
        LocationAccessStatus.settingsBlocked,
        precise: access.precise,
      ),
    );
  }

  void _onFix(DeviceFix fix, int generation) {
    if (generation != _generation || _subscription == null) return;
    if (_firstFixTimer != null) {
      _firstFixTimer!.cancel();
      _firstFixTimer = null;
    }
    _restartedForNoFix = false;
    if (fix.isMocked && !ref.read(allowMockLocationsProvider)) {
      AppLogger.warning('Ignored a location from a mock-location provider.');
      return;
    }
    if (_capturing) {
      _pending = fix; // Only the newest waiting fix matters.
      return;
    }
    final send = ref
        .read(uploadPolicyProvider)
        .shouldUpload(
          last: _lastSent,
          latitude: fix.latitude,
          longitude: fix.longitude,
          accuracy: fix.accuracy,
          now: _now(),
          inForeground: _inForeground,
        );
    if (send) unawaited(_capture(fix, generation));
  }

  /// Turns an accepted fix into a location event — its `event_uuid` is
  /// generated HERE, once, and kept for every retry — and hands it to the
  /// persistent offline queue. Independent of the network: GPS collection
  /// and local storage carry on while offline; [LocationSyncController]
  /// sends when it can.
  Future<void> _capture(DeviceFix fix, int generation) async {
    _capturing = true;
    try {
      final deviceId = _deviceId ??= await ref.read(locationDeviceIdProvider)();
      final battery = await ref.read(deviceInfoProvider).batteryLevel();
      final update = LocationUpdate(
        deviceId: deviceId,
        eventUuid: newEventUuid(),
        latitude: fix.latitude,
        longitude: fix.longitude,
        accuracy: fix.accuracy,
        speed: fix.speed,
        heading: fix.heading,
        batteryLevel: battery,
        recordedAt: fix.timestamp,
      );
      final invalid = update.validate(now: _now().toUtc());
      if (invalid != null) {
        AppLogger.warning('Skipped an invalid location fix: $invalid.');
        return;
      }
      // Stop sharing / logout happened while this fix was being prepared
      // (the awaits above): the stream is gone, so the fix is dropped — it
      // must not reach the queue after the queue was discarded.
      if (generation != _generation || _subscription == null) return;
      final result = await ref
          .read(locationSyncControllerProvider.notifier)
          .capture(update);
      if (generation != _generation || result == CaptureResult.noUser) {
        return;
      }
      // Spaced from this fix whether or not it could be stored, so a full
      // or failing database is not hammered with every GPS fix.
      _lastSent = SentFix(
        latitude: fix.latitude,
        longitude: fix.longitude,
        sentAt: _now(),
      );
    } catch (error) {
      AppLogger.error('Could not capture a location fix.', error);
    } finally {
      _capturing = false;
      final pending = _pending;
      _pending = null;
      if (pending != null && generation == _generation) {
        _onFix(pending, generation);
      }
    }
  }

  /// A 401 ends the session (the session listener then stops tracking).
  Future<bool> _expireOn401(Object error) async {
    if (error is UnauthorizedException && error.statusCode == 401) {
      await ref.read(authSessionProvider.notifier).expireSession();
      return true;
    }
    return false;
  }

  DateTime _now() => ref.read(locationClockProvider)();
}

final locationTrackingControllerProvider =
    NotifierProvider<LocationTrackingController, LocationTrackingState>(
      LocationTrackingController.new,
    );
