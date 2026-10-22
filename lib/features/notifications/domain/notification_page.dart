import 'app_notification.dart';

/// One page of `GET /notifications`, with the documented `meta` block
/// (`current_page`, `per_page`, `total`, `last_page`).
class NotificationPage {
  const NotificationPage({
    required this.items,
    required this.currentPage,
    required this.perPage,
    required this.total,
    required this.lastPage,
  });

  /// Newest first, as the server returns them.
  final List<AppNotification> items;
  final int currentPage;
  final int perPage;
  final int total;
  final int lastPage;

  bool get hasMore => currentPage < lastPage;
}

/// The signed-in user's server-side notification preferences, exactly as
/// `GET/PATCH /notifications/preferences` returns them: preference key ->
/// enabled.
///
/// Deliberately NOT mapped onto the Settings screen's local
/// `NotificationPreference` values: the documented keys
/// (`family_invitation`, `join_request`, `safety_reminder`,
/// `subscription_reminder`) don't match the local ones (`family_invitations`,
/// `sos_alerts`, `safety_reminders`, `general`), and the backend says
/// emergency events can't be switched off. That mapping waits for the final
/// key list.
class ServerNotificationPreferences {
  const ServerNotificationPreferences(this.values);

  final Map<String, bool> values;
}
