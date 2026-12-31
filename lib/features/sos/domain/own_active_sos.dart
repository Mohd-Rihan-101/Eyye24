import 'sos_responses.dart';

/// An SOS that the signed-in user raised and that may still be active,
/// remembered on this device so the sender can always get back to it.
///
/// The backend has no "my active SOS" list (only trigger, details,
/// acknowledge and resolve; docs/SOS_SENDER_ACTIVE_ALERT.md), so the ids
/// returned by `POST /families/{id}/sos` are kept here per user until the
/// server says the alert is over.
class OwnActiveSos {
  const OwnActiveSos({
    required this.sosId,
    required this.familyId,
    required this.userId,
    required this.triggeredAt,
    this.circleName,
  });

  final String sosId;
  final String familyId;

  /// The account that raised it (the signed-in user at the time).
  final int userId;

  /// The server's `triggered_at`, or the time the trigger was confirmed
  /// when the server sent none.
  final DateTime triggeredAt;

  /// The Safe Circle's name when the alert was raised, for display only.
  final String? circleName;

  ({String familyId, String sosId}) get key =>
      (familyId: familyId, sosId: sosId);

  Map<String, dynamic> toJson() => {
    'sos_id': sosId,
    'family_id': familyId,
    'user_id': userId,
    'triggered_at': triggeredAt.toUtc().toIso8601String(),
    if (circleName != null) 'circle_name': circleName,
  };

  /// Throws [FormatException] for anything missing or malformed.
  factory OwnActiveSos.fromJson(Map<String, dynamic> json) {
    final sosId = json['sos_id'];
    final familyId = json['family_id'];
    final userId = json['user_id'];
    final triggeredAt = json['triggered_at'];
    final circleName = json['circle_name'];
    if (sosId is! String || sosId.isEmpty) {
      throw const FormatException('own_sos.sos_id');
    }
    if (familyId is! String || familyId.isEmpty) {
      throw const FormatException('own_sos.family_id');
    }
    if (userId is! int) throw const FormatException('own_sos.user_id');
    final time = triggeredAt is String ? DateTime.tryParse(triggeredAt) : null;
    if (time == null) throw const FormatException('own_sos.triggered_at');
    if (circleName != null && circleName is! String) {
      throw const FormatException('own_sos.circle_name');
    }
    return OwnActiveSos(
      sosId: sosId,
      familyId: familyId,
      userId: userId,
      triggeredAt: time.toUtc(),
      circleName: circleName as String?,
    );
  }
}

/// What the app currently knows about a remembered SOS. Never "resolved":
/// a resolved alert is forgotten.
enum OwnSosCheck {
  /// `GET /families/{f}/sos/{s}` is running (or has not run yet in this
  /// app session).
  checking,

  /// The server said `status: active` (or the trigger just confirmed it).
  active,

  /// The last check failed (no connection, timeout, server error, an
  /// unreadable answer). Kept, never guessed as resolved.
  couldNotCheck,
}

class OwnActiveSosEntry {
  const OwnActiveSosEntry(this.record, this.check, {this.responses});

  final OwnActiveSos record;
  final OwnSosCheck check;

  /// Who has acknowledged, from the last SOS Details answer. Memory only
  /// (never saved); null = not available.
  final SosResponses? responses;

  OwnActiveSosEntry withCheck(OwnSosCheck check) =>
      OwnActiveSosEntry(record, check, responses: responses);

  /// The short responses line for the banner and Notifications ("No one
  /// has acknowledged yet", "1 of 3 acknowledged", ...); null until the
  /// server answered (checking / could not check).
  String? get responseLine =>
      check == OwnSosCheck.active ? sosResponsesShort(responses) : null;

  OwnActiveSosEntry withServerAnswer(SosResponses? responses) =>
      OwnActiveSosEntry(record, OwnSosCheck.active, responses: responses);
}
