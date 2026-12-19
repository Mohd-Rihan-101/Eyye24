import 'notification_payload.dart';

/// How a notification is presented in the Notification Center.
///
/// This is a UI grouping, not the wire contract: [NotificationType] stays the
/// single list of `data.type` values the backend has agreed to
/// (docs/FCM_BACKEND_CONTRACT.md). Only [familyInvitation] and [sosAlert]
/// have a confirmed type today, so a received push can only become one of
/// those two or [general]. [familyMemberJoined] and [safetyReminder] are
/// ready for the UI but nothing produces them until the backend defines
/// their types — map them in [fromType] then.
enum AppNotificationCategory {
  familyInvitation('Family invitation'),
  familyMemberJoined('Member joined'),
  sosAlert('Emergency alert'),
  safetyReminder('Safety reminder'),
  general('Notification');

  const AppNotificationCategory(this.label);

  /// Short label shown on the list item; also the title fallback.
  final String label;

  bool get isUrgent => this == sosAlert;

  static AppNotificationCategory fromType(NotificationType type) {
    return switch (type) {
      NotificationType.familyInvitation => familyInvitation,
      NotificationType.sosAlert => sosAlert,
      // Not an emergency: listed as a normal notification.
      NotificationType.sosAcknowledged => general,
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
