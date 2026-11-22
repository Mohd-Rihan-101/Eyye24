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
/// The documented keys (`family_invitation`, `join_request`,
/// `safety_reminder`, `subscription_reminder`) don't match the Settings
/// screen's local categories one-to-one. Settings maps only some of them
/// (`NotificationPreference.serverKey`, behind
/// `EYYE24_NOTIFICATION_PREFERENCES_API`); the final key list is still to be
/// confirmed by the backend.
class ServerNotificationPreferences {
  const ServerNotificationPreferences(this.values);

  final Map<String, bool> values;
}
