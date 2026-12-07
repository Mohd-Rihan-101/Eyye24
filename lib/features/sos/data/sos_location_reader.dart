import '../../location/data/device_location_service.dart';
import '../../location/domain/location_access.dart';

/// Coordinates attached to an SOS. Never logged.
class SosLocation {
  const SosLocation({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;
}

/// Reads the device location for an SOS without ever delaying it.
///
/// [start] begins one [SosLocationAttempt] when the countdown starts. It
/// never prompts: no permission or location off simply means no location.
/// When the alert is sent, [SosLocationAttempt.take] returns whatever
/// usable fix has arrived by then (or null) and closes the attempt, so a
/// fix that arrives later is ignored.
class SosLocationReader {
  /// [_clock] gives the current time; [_allowMocked] lets mock locations
  /// through (debug builds only).
  SosLocationReader(this._service, this._clock, this._allowMocked);

  final DeviceLocationService _service;
  final DateTime Function() _clock;
  final bool _allowMocked;

  /// How long a one-shot fix may take. The send never waits for it.
  static const currentPositionTimeLimit = Duration(seconds: 5);

  /// Older fixes are not presented as the user's current location.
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
  SosLocation? _current;
  SosLocation? _lastKnown;
  bool _closed = false;

  Future<void> _run() async {
    try {
      final access = await _reader._service.checkAccess();
      if (_closed || !access.isGranted) return;
      // Both at once: the cached fix is usually instant, the fresh one may
      // take seconds. Whichever is usable when the alert goes out is used.
      _reader._service.lastKnownPosition().then((fix) {
        if (!_closed) _lastKnown = _reader._usable(fix);
      }, onError: (Object _) {});
      final fix = await _reader._service.currentPosition(
        timeLimit: SosLocationReader.currentPositionTimeLimit,
      );
      if (!_closed) _current = _reader._usable(fix);
    } catch (_) {
      // No location; the alert is sent without it.
    }
  }

  /// The best location available right now (fresh fix first, then a recent
  /// cached one), or null. Closes the attempt: later fixes are ignored.
  SosLocation? take() {
    _closed = true;
    return _current ?? _lastKnown;
  }
}
