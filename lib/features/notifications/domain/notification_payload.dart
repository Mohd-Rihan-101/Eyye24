import 'dart:convert';

import 'push_message.dart';

/// Event types the backend may put in a push message's `data.type`.
///
/// Add a new value here (and a case in `resolveNotificationRoute`) to
/// support a future event. Anything not listed parses as [unknown] rather
/// than failing, so an older app build keeps working when the backend
/// starts sending a newer type.
enum NotificationType {
  familyInvitation('family_invitation'),

  /// The backend sends `sos` for SOS pushes and inbox records
  /// (`SosController` -> `NotificationService::notify`). `sos_alert` was the
  /// app's original name (used in hand-sent FCM HTTP v1 tests) and is still
  /// accepted, as an explicitly listed alias.
  sosAlert('sos', aliases: {'sos_alert'}),

  /// To the user when their Safety Reminder check-in is due
  /// (`ProcessSafetyReminders`, SAFETY-REMINDER-APIs.txt). Data:
  /// `recipient_user_id`, `due_at`.
  safetyReminderDue('safety_reminder_due'),

  /// Last chance to check in, 10 minutes before the Safe Circle is alerted:
  /// rings the user's own phones. Data: `recipient_user_id`, `due_at`.
  safetyCheckInRing('safety_checkin_ring'),

  /// To each Safe Circle member when someone missed a check-in. Data:
  /// `recipient_user_id`, `family_id`, `subject_user_id`, `due_at`,
  /// `location_shared`, and `alert_level` = `loud` when the server sent it
  /// on the loud channel. Older records may also hold coordinates; they are
  /// never displayed from the payload.
  safetyCheckMissed('safety_check_missed'),

  /// An SOS in the user's Safe Circle was resolved (`SosNotifier`), to every
  /// active member except the one who resolved it. Data: `sos_id`,
  /// `family_id`, `notification_id`. An update, not an emergency: never an
  /// alias of [sosAlert].
  sosResolved('sos_resolved'),

  /// To the member who raised an SOS, when another member acknowledged it
  /// (`SosNotifier`). Same data as [sosResolved]. The SOS may still be
  /// active.
  sosAcknowledged('sos_acknowledged'),
  unknown('');

  const NotificationType(this.wireValue, {this.aliases = const {}});

  /// The exact `data.type` string the backend sends.
  final String wireValue;

  /// Other exact strings that mean the same type. Matching is never by
  /// case or prefix.
  final Set<String> aliases;

  static NotificationType fromWire(String? value) {
    for (final type in values) {
      if (type == unknown) continue;
      if (type.wireValue == value || type.aliases.contains(value)) return type;
    }
    return unknown;
  }
}

/// The `data` block of a push message, parsed defensively.
///
/// A payload is only a hint about WHICH screen to open. It is never used as
/// proof of access and none of its values are shown as trusted content: the
/// destination screen loads what it displays from the authenticated API, so
/// a forged or stale payload can at most open a screen the signed-in user
/// could already reach.
class NotificationPayload {
  const NotificationPayload({
    required this.type,
    required this.rawType,
    required this.data,
    this.recipientUserId,
  });

  final NotificationType type;

  /// `data.type` as received — kept so an [NotificationType.unknown] payload
  /// can still be logged/diagnosed.
  final String rawType;

  /// The backend user id this message was addressed to, when the backend
  /// includes `recipient_user_id`. Used to drop a message that reaches a
  /// device after a different account signed in.
  final int? recipientUserId;

  /// The Android channel a push of this kind is shown on. Must agree with
  /// the channel the backend picks (`FcmService`), which Android uses while
  /// the app is in the background.
  AppNotificationChannel get channel => switch (type) {
    NotificationType.sosAlert => AppNotificationChannel.sosAlerts,
    NotificationType.safetyCheckInRing => AppNotificationChannel.checkInRing,
    NotificationType.safetyCheckMissed when data['alert_level'] == 'loud' =>
      AppNotificationChannel.missedCheckIn,
    _ => AppNotificationChannel.general,
  };

  /// Every `data` entry, stringified (FCM data values are always strings).
  final Map<String, String> data;

  factory NotificationPayload.fromData(Map<String, dynamic> data) {
    final strings = <String, String>{
      for (final entry in data.entries)
        if (entry.value != null) entry.key: entry.value.toString(),
    };
    final rawType = strings['type']?.trim() ?? '';
    return NotificationPayload(
      type: NotificationType.fromWire(rawType),
      rawType: rawType,
      recipientUserId: int.tryParse(strings['recipient_user_id'] ?? ''),
      data: Map.unmodifiable(strings),
    );
  }

  /// Decodes a payload previously produced by [encode] (the string attached
  /// to a locally displayed notification). Returns null for anything that
  /// isn't a JSON object, so a malformed tap payload is ignored, not thrown.
  static NotificationPayload? tryDecode(String? encoded) {
    if (encoded == null || encoded.isEmpty) return null;
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! Map) return null;
      return NotificationPayload.fromData(decoded.cast<String, dynamic>());
    } on FormatException {
      return null;
    }
  }

  String encode() => jsonEncode(data);
}
