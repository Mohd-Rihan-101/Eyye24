import 'location_json.dart';

/// Tracking status, from `GET /locations/me/status` (the signed-in user) or
/// `GET /families/{family}/members/{member}/tracking-status` (a member).
///
/// Documented fields: `tracking_enabled`, `sharing_enabled`,
/// `history_enabled`, `last_recorded_at`, `is_stale`. Each is null when the
/// response omits it — e.g. a member's status may not expose their sharing
/// flags.
class LocationTrackingStatus {
  const LocationTrackingStatus({
    this.trackingEnabled,
    this.sharingEnabled,
    this.historyEnabled,
    this.lastRecordedAt,
    this.isStale,
  });

  final bool? trackingEnabled;
  final bool? sharingEnabled;
  final bool? historyEnabled;
  final DateTime? lastRecordedAt;
  final bool? isStale;

  bool get isTracking => trackingEnabled == true;

  /// Parses the `data` of a status response. Throws a [FormatException]
  /// when none of the documented fields is present (an unexpected shape —
  /// never read as "disabled").
  factory LocationTrackingStatus.fromData(Object? data) {
    if (data is! Map) {
      throw const FormatException('Tracking status is not an object.');
    }
    const known = [
      'tracking_enabled',
      'sharing_enabled',
      'history_enabled',
      'last_recorded_at',
      'is_stale',
    ];
    if (!known.any((key) => hasField(data, key))) {
      throw const FormatException('Tracking status has no known fields.');
    }
    return LocationTrackingStatus(
      trackingEnabled: readBool(lookupField(data, 'tracking_enabled')),
      sharingEnabled: readBool(lookupField(data, 'sharing_enabled')),
      historyEnabled: readBool(lookupField(data, 'history_enabled')),
      lastRecordedAt: readDate(lookupField(data, 'last_recorded_at')),
      isStale: readBool(lookupField(data, 'is_stale')),
    );
  }

  LocationTrackingStatus copyWith({bool? trackingEnabled}) =>
      LocationTrackingStatus(
        trackingEnabled: trackingEnabled ?? this.trackingEnabled,
        sharingEnabled: sharingEnabled,
        historyEnabled: historyEnabled,
        lastRecordedAt: lastRecordedAt,
        isStale: isStale,
      );
}
