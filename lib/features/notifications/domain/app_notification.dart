import 'notification_payload.dart';

/// How a notification is presented in the Notification Center.
///
/// This is a UI grouping, not the wire contract: [NotificationType] stays the
/// single list of `data.type` values the backend has agreed to
/// (docs/FCM_BACKEND_CONTRACT.md, SAFETY-REMINDER-APIs.txt). A received
/// push becomes [familyInvitation], [sosAlert], [safetyReminder]
/// (`safety_reminder_due`, `safety_checkin_ring`), [safetyCheckMissed] (`safety_check_missed`),
/// [sosResolved] (`sos_resolved`), [sosAcknowledged] (`sos_acknowledged`) or
/// [general]. [familyMemberJoined] is ready for the UI but nothing produces
/// it until the backend defines its type — map it in [fromType] then.
enum AppNotificationCategory {
  familyInvitation('Family invitation'),
  familyMemberJoined('Member joined'),
  sosAlert('Emergency alert'),
  safetyReminder('Safety reminder'),
  safetyCheckMissed('Missed check-in'),
  sosResolved('SOS update'),
  sosAcknowledged('SOS update'),
  general('Notification');

  const AppNotificationCategory(this.label);

  /// Short label shown on the list item; also the title fallback.
  final String label;

  bool get isUrgent => this == sosAlert;

  static AppNotificationCategory fromType(NotificationType type) {
    return switch (type) {
      NotificationType.familyInvitation => familyInvitation,
      NotificationType.sosAlert => sosAlert,
      NotificationType.safetyReminderDue => safetyReminder,
      NotificationType.safetyCheckInRing => safetyReminder,
      NotificationType.safetyCheckMissed => safetyCheckMissed,
      NotificationType.sosResolved => sosResolved,
      NotificationType.sosAcknowledged => sosAcknowledged,
      NotificationType.unknown => general,
    };
  }
}

/// One entry in the Notification Center.
///
/// The shape (id, category, title, message, timestamp, read flag) is what a
/// future authenticated notification-list API is expected to return, so the
/// screen does not change when that source is added.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.category,
    required this.title,
    required this.message,
    required this.receivedAt,
    this.isRead = false,
    this.payload,
  });

  final String id;
  final AppNotificationCategory category;
  final String title;
  final String message;
  final DateTime receivedAt;
  final bool isRead;

  /// The push payload this entry came from, used only to pick which screen a
  /// tap opens (via `NotificationTapRouter`). Null when there is nothing to
  /// open.
  final NotificationPayload? payload;

  AppNotification copyWith({bool? isRead}) {
    return AppNotification(
      id: id,
      category: category,
      title: title,
      message: message,
      receivedAt: receivedAt,
      isRead: isRead ?? this.isRead,
      payload: payload,
    );
  }
}
