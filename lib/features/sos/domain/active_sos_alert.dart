import 'sos_alert.dart';

/// One entry of `GET /sos/active`: an active SOS of one of the user's Safe
/// Circles, with what the list shows about it.
///
/// Separate from [SosAlert], which requires a `status` this endpoint does
/// not send (every entry is active).
class ActiveSosAlert {
  const ActiveSosAlert({
    required this.sosId,
    required this.familyId,
    this.familyName,
    this.triggeredByName,
    this.raisedByMe = false,
    this.latitude,
    this.longitude,
    this.triggeredAt,
    this.acknowledgedByMe = false,
    this.ackCount = 0,
  });

  final String sosId;
  final String familyId;
  final String? familyName;

  /// Null when the sender's account no longer exists.
  final String? triggeredByName;
  final bool raisedByMe;

  /// Both set, or both null.
  final double? latitude;
  final double? longitude;
  final DateTime? triggeredAt;
  final bool acknowledgedByMe;

  /// How many members acknowledged it, the user included.
  final int ackCount;

  bool get hasLocation => latitude != null && longitude != null;

  /// Throws [FormatException] only without a valid SOS or circle id: the
  /// alert could not be opened. Any other unusable field is treated as not
  /// sent, so a detail never hides an emergency.
  factory ActiveSosAlert.fromJson(Map<String, dynamic> json) {
    var latitude = _orNull(
      () => parseSosCoordinate(json['latitude'], 90, 'latitude'),
    );
    var longitude = _orNull(
      () => parseSosCoordinate(json['longitude'], 180, 'longitude'),
    );
    if (latitude == null || longitude == null) latitude = longitude = null;
    final ackCount = json['ack_count'];
    return ActiveSosAlert(
      sosId: parseSosId(json['sos_id'], 'sos_id'),
      familyId: parseSosId(json['family_id'], 'family_id'),
      familyName: _text(json['family_name']),
      triggeredByName: _text(json['triggered_by_name']),
      raisedByMe: json['raised_by_me'] == true,
      latitude: latitude,
      longitude: longitude,
      triggeredAt: _orNull(
        () => parseSosTime(json['triggered_at'], 'triggered_at'),
      ),
      acknowledgedByMe: json['acknowledged_by_me'] == true,
      ackCount: ackCount is int && ackCount > 0 ? ackCount : 0,
    );
  }

  static T? _orNull<T>(T? Function() parse) {
    try {
      return parse();
    } on FormatException {
      return null;
    }
  }

  static String? _text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;
}
