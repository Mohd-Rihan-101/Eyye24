/// Whether this device can provide the user's location right now.
enum LocationAccessStatus {
  /// Location services are on and the app holds a foreground location
  /// permission (precise or approximate, see [LocationAccess.precise]).
  granted,

  /// The permission has not been granted yet (or was denied once); it can
  /// be requested again.
  denied,

  /// Denied permanently ("Don't ask again", or denied twice on Android 11+):
  /// only the app's system settings can change it.
  deniedForever,

  /// Location services (GPS) are switched off for the whole device.
  serviceDisabled,

  /// Location services are ON and permission is granted, but the phone's
  /// location settings still refused updates — e.g. Google Play services'
  /// settings check fails while "Google Location Accuracy" is off. Never
  /// reported as [serviceDisabled]: that would tell the user something
  /// that isn't true.
  settingsBlocked,

  /// The platform could not report a status.
  unavailable,
}

class LocationAccess {
  const LocationAccess(this.status, {this.precise = false});

  static const unknown = LocationAccess(LocationAccessStatus.unavailable);

  final LocationAccessStatus status;

  /// True for precise (fine) location; false when the user granted only
  /// approximate location (positions are then accurate to ~1-3 km).
  final bool precise;

  bool get isGranted => status == LocationAccessStatus.granted;

  @override
  bool operator ==(Object other) =>
      other is LocationAccess &&
      other.status == status &&
      other.precise == precise;

  @override
  int get hashCode => Object.hash(status, precise);
}

/// A position reported by the device's location provider.
class DeviceFix {
  const DeviceFix({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.timestamp,
    this.speed,
    this.heading,
    this.isMocked = false,
  });

  final double latitude;
  final double longitude;

  /// Metres.
  final double accuracy;

  /// The fix time, in UTC.
  final DateTime timestamp;

  /// Null when the provider did not measure it.
  final double? speed;
  final double? heading;

  /// Reported by a mock-location app rather than real hardware.
  final bool isMocked;
}

/// Thrown by the position stream when access is lost while tracking (the
/// permission was revoked or location services were switched off).
class LocationAccessLostException implements Exception {
  const LocationAccessLostException(this.status);

  final LocationAccessStatus status;

  @override
  String toString() => 'LocationAccessLostException($status)';
}
