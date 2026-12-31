import 'sos_responses.dart';

/// The SOS alert statuses the backend uses (FCM-apis.txt APIs 10, 14-16;
/// the backend source sets only `active` and `resolved`).
enum SosStatus {
  active('active'),
  resolved('resolved');

  const SosStatus(this.wireValue);

  /// The exact `status` string returned by the backend.
  final String wireValue;

  static SosStatus? fromWire(Object? value) {
    for (final status in values) {
      if (status.wireValue == value) return status;
    }
    return null;
  }
}

/// An SOS alert as returned by `POST /families/{id}/sos` (201) and
/// `GET /families/{id}/sos/{sos}` (200).
///
/// PROVISIONAL mapping from the illustrative responses in FCM-apis.txt plus
/// the backend's `SosController` source (not yet confirmed as deployed):
/// required `sos_id`, `family_id`, `triggered_by`, `status`; optional
/// `message`, `latitude`/`longitude` (both or neither), `triggered_at`,
/// `resolved_at`. The create response has no message or location.
class SosAlert {
  const SosAlert({
    required this.sosId,
    required this.familyId,
    required this.triggeredBy,
    required this.status,
    this.message,
    this.latitude,
    this.longitude,
    this.triggeredAt,
    this.resolvedAt,
    this.responses,
  });

  final String sosId;
  final String familyId;

  /// The user id of the member who raised the alert.
  final String triggeredBy;
  final SosStatus status;
  final String? message;
  final double? latitude;
  final double? longitude;
  final DateTime? triggeredAt;
  final DateTime? resolvedAt;

  /// Who has acknowledged, when the server says so; null = not available
  /// (an older backend sends no acknowledgement fields).
  final SosResponses? responses;

  bool get hasLocation => latitude != null && longitude != null;

  bool get isActive => status == SosStatus.active;

  /// This alert after a confirmed `resolve`. The resolve response carries
  /// no `resolved_at`, so it is left unknown until the alert is reloaded.
  SosAlert asResolved() => SosAlert(
    sosId: sosId,
    familyId: familyId,
    triggeredBy: triggeredBy,
    status: SosStatus.resolved,
    message: message,
    latitude: latitude,
    longitude: longitude,
    triggeredAt: triggeredAt,
    resolvedAt: resolvedAt,
    responses: responses,
  );

  /// Throws [FormatException] for a missing or wrongly typed field — never
  /// fills one in.
  factory SosAlert.fromJson(Map<String, dynamic> json) {
    final status = SosStatus.fromWire(json['status']);
    if (status == null) throw const FormatException('sos.status');
    final message = json['message'];
    if (message != null && message is! String) {
      throw const FormatException('sos.message');
    }
    final latitude = parseSosCoordinate(json['latitude'], 90, 'latitude');
    final longitude = parseSosCoordinate(json['longitude'], 180, 'longitude');
    if ((latitude == null) != (longitude == null)) {
      throw const FormatException('sos.latitude/longitude');
    }
    return SosAlert(
      sosId: parseSosId(json['sos_id'], 'sos_id'),
      familyId: parseSosId(json['family_id'], 'family_id'),
      triggeredBy: parseSosId(json['triggered_by'], 'triggered_by'),
      status: status,
      message: message is String && message.trim().isNotEmpty
          ? message.trim()
          : null,
      latitude: latitude,
      longitude: longitude,
      triggeredAt: parseSosTime(json['triggered_at'], 'triggered_at'),
      resolvedAt: parseSosTime(json['resolved_at'], 'resolved_at'),
      responses: SosResponses.tryParse(json),
    );
  }
}

/// The `data` of `POST /families/{id}/sos/{sos}/acknowledge`.
class SosAcknowledgement {
  const SosAcknowledgement({required this.sosId, required this.userId});

  final String sosId;

  /// The acknowledging user (the signed-in user).
  final String userId;

  factory SosAcknowledgement.fromJson(Map<String, dynamic> json) {
    if (json['acknowledged'] != true) {
      throw const FormatException('sos.acknowledged');
    }
    return SosAcknowledgement(
      sosId: parseSosId(json['sos_id'], 'sos_id'),
      userId: parseSosId(json['user_id'], 'user_id'),
    );
  }
}

/// A backend id: a positive int or a non-empty string, kept as a string.
String parseSosId(Object? value, String field) {
  if (value is int && value > 0) return '$value';
  if (value is String && value.trim().isNotEmpty) return value.trim();
  throw FormatException('sos.$field');
}

/// An optional coordinate. Decimal columns may come back as JSON strings, so
/// a numeric string is accepted; anything out of range is rejected.
double? parseSosCoordinate(Object? value, double limit, String field) {
  if (value == null) return null;
  final parsed = value is num
      ? value.toDouble()
      : (value is String ? double.tryParse(value.trim()) : null);
  if (parsed == null || !parsed.isFinite || parsed.abs() > limit) {
    throw FormatException('sos.$field');
  }
  return parsed;
}

/// An optional timestamp. The contract says all dates are UTC, so one sent
/// without a zone (Laravel's `Y-m-d H:i:s` for an uncast column) is read as
/// UTC rather than as device-local time.
DateTime? parseSosTime(Object? value, String field) {
  if (value == null) return null;
  final parsed = value is String ? DateTime.tryParse(value.trim()) : null;
  if (parsed == null) throw FormatException('sos.$field');
  if (parsed.isUtc) return parsed;
  return DateTime.utc(
    parsed.year,
    parsed.month,
    parsed.day,
    parsed.hour,
    parsed.minute,
    parsed.second,
    parsed.millisecond,
    parsed.microsecond,
  );
}
