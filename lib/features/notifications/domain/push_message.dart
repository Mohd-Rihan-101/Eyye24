/// A received push message, reduced to what the app uses — keeps the
/// `firebase_messaging` types out of the controller and its tests.
class PushMessage {
  const PushMessage({
    this.messageId,
    this.title,
    this.body,
    this.data = const {},
  });

  final String? messageId;

  /// Title/body of the message's `notification` block; both null for a
  /// data-only message.
  final String? title;
  final String? body;

  final Map<String, dynamic> data;

  bool get hasNotification => title != null || body != null;
}

/// Whether the OS will let this app show notifications.
enum PushPermissionStatus {
  /// Not asked yet (or, on Android 13+, not yet answered).
  notDetermined,
  granted,

  /// iOS only: delivered quietly to the Notification Centre.
  provisional,
  denied;

  bool get canShowNotifications => this == granted || this == provisional;
}

/// Android notification channels. Users control sound/importance per
/// channel in system settings, so SOS alerts get their own channel and can
/// stay loud even if general notifications are silenced.
enum AppNotificationChannel {
  general(
    id: 'eyye24_general',
    name: 'General',
    description: 'Family invitations and other account updates.',
  ),
  sosAlerts(
    id: 'eyye24_sos_alerts',
    name: 'SOS alerts',
    description: 'Emergency alerts from your family members.',
  );

  const AppNotificationChannel({
    required this.id,
    required this.name,
    required this.description,
  });

  /// Must match `android_channel_id` in messages the backend sends, and (for
  /// [general]) the default channel declared in AndroidManifest.xml.
  final String id;
  final String name;
  final String description;
}
