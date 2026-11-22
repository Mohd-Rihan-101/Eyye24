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
///
/// Android fixes a channel's sound and vibration when it is first created,
/// so changing either needs a NEW channel id. [sosAlerts] is on `_v2` (its
/// own sound + vibration pattern); see [legacySosAlertsChannelId].
enum AppNotificationChannel {
  general(
    id: 'eyye24_general',
    name: 'General',
    description: 'Family invitations and other account updates.',
  ),
  sosAlerts(
    id: 'eyye24_sos_alerts_v2',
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

/// The SOS channel used before it got its own sound and vibration. No
/// longer created or used; on installs that already have it, it is left in
/// place (not deleted) so the user's settings aren't touched without asking.
const legacySosAlertsChannelId = 'eyye24_sos_alerts';
