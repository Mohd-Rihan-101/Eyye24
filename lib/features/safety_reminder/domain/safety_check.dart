/// The statuses `POST /families/{id}/safety-check` accepts
/// (EYYE24_FCM_All_18_APIs_Postman_Collection.json: "Allowed statuses:
/// safe, need_help").
///
/// What [needHelp] triggers on the backend (a family alert? an SOS?) is not
/// documented, so nothing in the app sends it yet.
enum SafetyCheckStatus {
  safe('safe'),
  needHelp('need_help');

  const SafetyCheckStatus(this.wireValue);

  /// The exact `status` string sent and returned by the backend.
  final String wireValue;

  static SafetyCheckStatus? fromWire(Object? value) {
    for (final status in values) {
      if (status.wireValue == value) return status;
    }
    return null;
  }
}

/// A recorded safety check-in: the `data` of a successful
/// `POST /families/{id}/safety-check`.
///
/// PROVISIONAL mapping: FCM-apis.txt API 12 only gives an illustrative
/// `201` (`checkin_id`, `family_id`, `user_id`, `status`, `checked_in_at`);
/// the real response has not been confirmed by the backend developer.
class SafetyCheckIn {
  const SafetyCheckIn({
    required this.checkinId,
    required this.familyId,
    required this.userId,
    required this.status,
    required this.checkedInAt,
  });

  final String checkinId;
  final String familyId;
  final String userId;
  final SafetyCheckStatus status;
  final DateTime checkedInAt;

  /// Throws [FormatException] for a missing or wrongly typed field — never
  /// fills one in.
  factory SafetyCheckIn.fromJson(Map<String, dynamic> json) {
    final status = SafetyCheckStatus.fromWire(json['status']);
    final checkedInAt = json['checked_in_at'];
    final parsedTime = checkedInAt is String
        ? DateTime.tryParse(checkedInAt)
        : null;
    if (status == null) throw const FormatException('safety_check.status');
    if (parsedTime == null) {
      throw const FormatException('safety_check.checked_in_at');
    }
    return SafetyCheckIn(
      checkinId: _id(json['checkin_id'], 'checkin_id'),
      familyId: _id(json['family_id'], 'family_id'),
      userId: _id(json['user_id'], 'user_id'),
      status: status,
      checkedInAt: parsedTime,
    );
  }

  static String _id(Object? value, String field) {
    if (value is int && value > 0) return '$value';
    if (value is String && value.trim().isNotEmpty) return value.trim();
    throw FormatException('safety_check.$field');
  }
}
