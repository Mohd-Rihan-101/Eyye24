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
  ),

  /// Rings this phone when its own user is about to miss a check-in. Plays
  /// its own chime at ALARM volume. On `_v2`: `_v1` played the phone's alarm
  /// sound, which was mistaken for a call. Phones that have `_v1` keep it
  /// unused, like [legacySosAlertsChannelId].
  checkInRing(
    id: 'eyye24_checkin_ring_v2',
    name: 'Check-in ring',
    description: 'Rings when you are about to miss your safety check-in.',
  ),

  /// Loud alert when another circle member missed a check-in. Plays the same
  /// chime as [checkInRing] but at NOTIFICATION volume, so silent mode and Do
  /// Not Disturb still apply. On `_v2` for the same reason.
  missedCheckIn(
    id: 'eyye24_missed_checkin_v2',
    name: 'Missed check-in alerts',
    description: 'Loud alert when a Safe Circle member misses a check-in.',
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
