import 'dart:math';

/// One GPS fix to send with `POST /locations/update`.
///
/// Built only from a real device position (see `GeolocatorLocationService`)
/// — never from test or default coordinates. [toJson] matches the Phase 1
/// Postman body exactly. `speed` / `heading` / `battery_level` are omitted
/// when the device did not measure them, rather than sent as a made-up 0.
class LocationUpdate {
  const LocationUpdate({
    required this.deviceId,
    required this.eventUuid,
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.recordedAt,
    this.speed,
    this.heading,
    this.batteryLevel,
  });

  /// This installation's registered `device_id` (`InstallationIdStore`).
  final String deviceId;

  /// Fresh for every new fix ([newEventUuid]).
  final String eventUuid;
  final double latitude;
  final double longitude;

  /// Metres.
  final double accuracy;

  /// The GPS fix time (not the upload time); sent in UTC.
  final DateTime recordedAt;
  final double? speed;
  final double? heading;
  final int? batteryLevel;

  /// Why this fix must not be sent, or null when it is valid: out-of-range
  /// or non-finite coordinates, the (0, 0) "no fix" placeholder, a negative
  /// accuracy, or a timestamp in the future / older than [maxAge].
  String? validate({
    required DateTime now,
    Duration maxAge = const Duration(minutes: 10),
  }) {
    if (!latitude.isFinite || latitude < -90 || latitude > 90) {
      return 'latitude out of range';
    }
    if (!longitude.isFinite || longitude < -180 || longitude > 180) {
      return 'longitude out of range';
    }
    if (latitude == 0 && longitude == 0) return 'no fix (0, 0)';
    if (!accuracy.isFinite || accuracy < 0) return 'invalid accuracy';
    if (recordedAt.isAfter(now.add(const Duration(minutes: 2)))) {
      return 'fix time is in the future';
    }
    if (now.difference(recordedAt) > maxAge) return 'fix is too old';
    return null;
  }

  Map<String, Object> toJson() => {
    'device_id': deviceId,
    'event_uuid': eventUuid,
    'latitude': latitude,
    'longitude': longitude,
    'accuracy': _round(accuracy, 2),
    'speed': ?_finiteNonNegative(speed),
    'heading': ?_finiteNonNegative(heading),
    'battery_level': ?batteryLevel,
    'recorded_at': recordedAt.toUtc().toIso8601String(),
  };

  /// One item of `POST /locations/batch`: the same fields as [toJson]
  /// without `device_id`, which the batch carries once at the top level.
  Map<String, Object> toBatchItemJson() =>
      Map.of(toJson())..remove('device_id');

  static double? _finiteNonNegative(double? value) =>
      value != null && value.isFinite && value >= 0 ? _round(value, 2) : null;

  static double _round(double value, int places) {
    final factor = pow(10, places);
    return (value * factor).round() / factor;
  }
}

/// A random (version 4) UUID, e.g. `3f2b8c1e-9a4d-4e7b-8c2a-5d6e7f8a9b0c`.
String newEventUuid([Random? random]) {
  final rng = random ?? Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
  bytes[8] = (bytes[8] & 0x3f) | 0x80; // RFC 4122 variant
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
