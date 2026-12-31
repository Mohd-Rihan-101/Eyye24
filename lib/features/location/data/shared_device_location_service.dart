import 'dart:async';

import '../domain/location_access.dart';
import 'device_location_service.dart';

/// A [DeviceLocationService] whose [watchPositions] can be listened to by
/// several features at once (normal location sharing, an active SOS), on ONE
/// real position stream and foreground service.
///
/// Needed because `geolocator` keeps one position stream per app: a second
/// caller is handed the first one's stream and its settings are ignored. A
/// feature falling back to the GPS source, or restarting a stream that never
/// delivered, would then silently change nothing while another one listens.
///
/// - Each listener has its own subscription; the real stream stops when the
///   last one cancels. With a single listener every call passes straight
///   through.
/// - `useLocationManager: true` wins: if the open stream uses the fused
///   provider it is reopened on the GPS source, for everyone. It then stays
///   there until it closes.
/// - Listening while the open stream has been silent for
///   [silentRestartAfter] reopens it.
/// - An error is delivered to every listener and ENDS the stream; each one
///   decides itself whether to listen again.
///
/// Opening or reopening the stream starts a foreground service, so callers
/// only listen while the app is visible (Android 12+).
class SharedDeviceLocationService implements DeviceLocationService {
  SharedDeviceLocationService(
    this._inner, {
    this.silentRestartAfter = const Duration(seconds: 30),
  });

  final DeviceLocationService _inner;

  /// Shorter than the tracking controller's first-fix timeout, so its one
  /// restart of a stream without fixes really reopens the shared stream.
  final Duration silentRestartAfter;

  final List<_Listener> _listeners = [];
  StreamSubscription<DeviceFix>? _upstream;
  bool _upstreamUsesLocationManager = false;

  /// Time since the real stream was opened or last delivered a fix.
  final Stopwatch _silence = Stopwatch();

  @override
  Stream<DeviceFix> watchPositions({bool useLocationManager = false}) =>
      _SharedPositions(this, useLocationManager);

  StreamSubscription<DeviceFix> _listen(
    bool useLocationManager,
    void Function(DeviceFix fix)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    late final _Listener listener;
    // Synchronous, like the plugin's own stream: a listener sees a fix or an
    // error at the same moment as without this class.
    listener = StreamController<DeviceFix>(
      sync: true,
      onCancel: () => _remove(listener),
    );
    final subscription = listener.stream.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
    try {
      _join(useLocationManager);
    } catch (error, stackTrace) {
      // Not in the list yet, so this only drops the unused subscription. A
      // failed reopen also lost the stream of everyone already listening.
      unawaited(subscription.cancel());
      _endAll(error, stackTrace);
      rethrow;
    }
    _listeners.add(listener);
    return subscription;
  }

  void _join(bool useLocationManager) {
    if (_upstream == null) {
      _open(useLocationManager);
      return;
    }
    final needsLocationManager =
        useLocationManager && !_upstreamUsesLocationManager;
    if (needsLocationManager || _silence.elapsed >= silentRestartAfter) {
      unawaited(_close());
      _open(useLocationManager || _upstreamUsesLocationManager);
    }
  }

  void _open(bool useLocationManager) {
    _upstreamUsesLocationManager = useLocationManager;
    _upstream = _inner
        .watchPositions(useLocationManager: useLocationManager)
        .listen(_onFix, onError: _endAll, onDone: _onDone);
    _silence
      ..reset()
      ..start();
  }

  Future<void> _close() {
    final upstream = _upstream;
    _upstream = null;
    _silence.stop();
    return upstream?.cancel() ?? Future<void>.value();
  }

  Future<void>? _remove(_Listener listener) {
    // False for a listener already ended by an error.
    if (!_listeners.remove(listener) || _listeners.isNotEmpty) return null;
    return _close();
  }

  void _onFix(DeviceFix fix) {
    _silence.reset();
    // A listener may cancel, itself or another one, while handling the fix.
    for (final listener in List.of(_listeners)) {
      if (_listeners.contains(listener)) listener.add(fix);
    }
  }

  /// Everyone is detached BEFORE the error is delivered, so a listener that
  /// listens again from its error handler opens a new stream and is not
  /// ended by this same error.
  void _endAll(Object error, StackTrace stackTrace) {
    for (final listener in _detachAll()) {
      if (listener.hasListener) listener.addError(error, stackTrace);
      unawaited(listener.close());
    }
  }

  void _onDone() {
    for (final listener in _detachAll()) {
      unawaited(listener.close());
    }
  }

  List<_Listener> _detachAll() {
    final ended = List.of(_listeners);
    _listeners.clear();
    unawaited(_close());
    return ended;
  }

  @override
  Future<LocationAccess> checkAccess() => _inner.checkAccess();

  @override
  Future<LocationAccess> requestAccess() => _inner.requestAccess();

  @override
  Future<DeviceFix?> lastKnownPosition() => _inner.lastKnownPosition();

  @override
  Future<DeviceFix?> currentPosition({required Duration timeLimit}) =>
      _inner.currentPosition(timeLimit: timeLimit);

  @override
  Future<bool> openAppSettings() => _inner.openAppSettings();

  @override
  Future<bool> openLocationSettings() => _inner.openLocationSettings();
}

typedef _Listener = StreamController<DeviceFix>;

/// Joins the shared stream when listened to. A [Stream] of its own rather
/// than a controller's, so a real stream that cannot be opened throws from
/// `listen`, as it does without sharing.
class _SharedPositions extends Stream<DeviceFix> {
  _SharedPositions(this._service, this._useLocationManager);

  final SharedDeviceLocationService _service;
  final bool _useLocationManager;

  @override
  StreamSubscription<DeviceFix> listen(
    void Function(DeviceFix event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _service._listen(
    _useLocationManager,
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
}
