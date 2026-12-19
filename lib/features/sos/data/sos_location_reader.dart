import '../../location/data/device_location_service.dart';
import '../../location/domain/location_access.dart';

/// Coordinates attached to an SOS. Never logged.
class SosLocation {
  const SosLocation({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;
}

/// Why an alert went out without a location. Shown as fixed app text.
enum SosLocationMissingReason {
  /// Location permission is not granted to EYYE24.
  permissionOff,

  /// Location services are off on the phone.
  serviceOff,

  /// Access was fine, but no usable fix (fresh enough, not mocked) was
  /// ready when the alert was sent.
  noFix,
}

/// Reads the device location for an SOS without ever delaying it.
///
/// [start] begins one [SosLocationAttempt], as soon as the SOS screen opens
/// (warm-up) and again when the countdown starts if the earlier attempt
/// ended without a fix. It never prompts: no permission or location off
/// simply means no location. When the alert is sent,
/// [SosLocationAttempt.take] returns whatever usable fix exists by then (or
/// null) and closes the attempt, so a fix that arrives later is ignored.
class SosLocationReader {
  /// [_clock] gives the current time; [_allowMocked] lets mock locations
  /// through (debug builds only).
  SosLocationReader(this._service, this._clock, this._allowMocked);

  final DeviceLocationService _service;
  final DateTime Function() _clock;
  final bool _allowMocked;

  /// How long ONE fresh-fix request may take. The send never waits for it.
  static const currentPositionTimeLimit = Duration(seconds: 5);

  /// While no usable fix has arrived, the attempt asks again, one request at
  /// a time, at most this many times (about 20 s of searching in total).
  static const maxCurrentPositionRequests = 4;

  /// Older fixes are not presented as the user's current location. Checked
  /// when the alert is sent, not when the fix arrived.
  static const maxFixAge = Duration(minutes: 2);

  SosLocationAttempt start() {
    final attempt = SosLocationAttempt._(this);
    attempt._run();
    return attempt;
  }

  SosLocation? _usable(DeviceFix? fix) {
    if (fix == null) return null;
    if (fix.isMocked && !_allowMocked) return null;
    final lat = fix.latitude;
    final lng = fix.longitude;
    if (!lat.isFinite || !lng.isFinite || lat.abs() > 90 || lng.abs() > 180) {
      return null;
    }
    final age = _clock().toUtc().difference(fix.timestamp.toUtc());
    if (age > maxFixAge) return null;
    return SosLocation(latitude: lat, longitude: lng);
  }
}

class SosLocationAttempt {
  SosLocationAttempt._(this._reader);

  final SosLocationReader _reader;
  DeviceFix? _current;
  DeviceFix? _lastKnown;
  LocationAccessStatus? _access;
  bool _closed = false;
  bool _running = true;

  /// Still looking (no usable fresh fix yet, requests left).
  bool get isRunning => _running && !_closed;

  /// A usable fix is available right now.
  bool get hasUsableFix =>
      _reader._usable(_current) != null || _reader._usable(_lastKnown) != null;

  Future<void> _run() async {
    try {
      final access = await _reader._service.checkAccess();
      _access = access.status;
      if (_closed || !access.isGranted) return;
      // Both at once: the cached fix is usually instant, the fresh one may
      // take seconds. Whichever is usable when the alert goes out is used.
      _reader._service.lastKnownPosition().then((fix) {
        if (!_closed) _lastKnown = fix;
      }, onError: (Object _) {});
      for (var i = 0; i < SosLocationReader.maxCurrentPositionRequests; i++) {
        if (_closed) return;
        final fix = await _reader._service.currentPosition(
          timeLimit: SosLocationReader.currentPositionTimeLimit,
        );
        if (_closed) return;
        if (fix != null) _current = fix;
        if (_reader._usable(fix) != null) return;
      }
    } catch (_) {
      // No location; the alert is sent without it.
    } finally {
      _running = false;
    }
  }

  /// The best location available right now (fresh fix first, then a recent
  /// cached one), or null. Both are checked for age NOW. Closes the
  /// attempt: later fixes are ignored.
  SosLocation? take() {
    _closed = true;
    return _reader._usable(_current) ?? _reader._usable(_lastKnown);
  }

  /// Why [take] had nothing, from the access seen by this attempt.
  SosLocationMissingReason get missingReason => switch (_access) {
    LocationAccessStatus.denied ||
    LocationAccessStatus.deniedForever => SosLocationMissingReason.permissionOff,
    LocationAccessStatus.serviceDisabled => SosLocationMissingReason.serviceOff,
    _ => SosLocationMissingReason.noFix,
  };
}
