import 'sos_alert.dart';

/// One position the sender's phone sent while their SOS was active: a row
/// of `GET /families/{f}/sos/{s}/locations`. Never logged.
class SosLocationPoint {
  const SosLocationPoint({
    required this.latitude,
    required this.longitude,
    required this.recordedAt,
    this.accuracy,
  });

  final double latitude;
  final double longitude;

  /// When the phone measured it, in UTC.
  final DateTime recordedAt;

  /// Metres; null when the server sent no usable value.
  final double? accuracy;

  /// Throws [FormatException] without a usable position or time.
  ///
  /// The server sends decimals as strings and `recorded_at` without a zone
  /// ("2026-12-24 10:00:00"); [parseSosTime] reads that as UTC, not as this
  /// phone's local time.
  factory SosLocationPoint.fromJson(Map<String, dynamic> json) {
    final latitude = parseSosCoordinate(json['latitude'], 90, 'latitude');
    final longitude = parseSosCoordinate(json['longitude'], 180, 'longitude');
    final recordedAt = parseSosTime(json['recorded_at'], 'recorded_at');
    if (latitude == null || longitude == null || recordedAt == null) {
      throw const FormatException('sos.location');
    }
    final raw = json['accuracy'];
    final accuracy = raw is num
        ? raw.toDouble()
        : (raw is String ? double.tryParse(raw.trim()) : null);
    return SosLocationPoint(
      latitude: latitude,
      longitude: longitude,
      recordedAt: recordedAt,
      accuracy: accuracy != null && accuracy.isFinite && accuracy >= 0
          ? accuracy
          : null,
    );
  }
}

/// One page of the trail. The server sorts it oldest first, 100 per page,
/// so the newest position is the last one of the last page.
class SosTrailPage {
  const SosTrailPage({required this.points, required this.lastPage});

  final List<SosLocationPoint> points;

  /// The number of the last page (1 when there are no points).
  final int lastPage;

  /// The newest position on this page, or null when it is empty.
  SosLocationPoint? get newest => points.lastOrNull;
}

/// `GET /families/{f}/sos/{s}/tracking-status`.
class SosTrackingStatus {
  const SosTrackingStatus({
    required this.status,
    required this.isStale,
    this.lastRecordedAt,
  });

  final SosStatus status;

  /// The newest position's time in UTC; null when none was ever sent.
  final DateTime? lastRecordedAt;

  /// The server's own answer: no position, or none for over 2 minutes.
  final bool isStale;

  /// Throws [FormatException] for a missing or wrongly typed field.
  factory SosTrackingStatus.fromJson(Map<String, dynamic> json) {
    final status = SosStatus.fromWire(json['status']);
    if (status == null) throw const FormatException('sos.status');
    final isStale = json['is_stale'];
    if (isStale is! bool) throw const FormatException('sos.is_stale');
    return SosTrackingStatus(
      status: status,
      isStale: isStale,
      lastRecordedAt: parseSosTime(
        json['last_recorded_at'],
        'last_recorded_at',
      ),
    );
  }
}
