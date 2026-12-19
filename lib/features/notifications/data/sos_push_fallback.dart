import '../domain/notification_payload.dart';
import '../domain/push_message.dart';
import 'local_notification_presenter.dart';

/// Fixed app text for an SOS push that arrived WITHOUT a `notification`
/// block (data-only). Never taken from the message: data values are only
/// used to choose the screen a tap opens.
const sosFallbackTitle = 'Emergency alert';
const sosFallbackBody = 'A Safe Circle member needs help. Tap to open.';

/// Fixed app text for a data-only `sos_acknowledged` push (sent to the
/// member who raised the SOS). No name: one from the data block would be
/// unverified, and the alert screen shows who acknowledged from the server.
const sosAcknowledgedFallbackTitle = 'Your SOS was acknowledged';
const sosAcknowledgedFallbackBody =
    'A member of your Safe Circle acknowledged your SOS. Tap to open.';

/// Shows a data-only SOS push on the SOS channel, and a data-only
/// `sos_acknowledged` push on the general channel (it is not an
/// emergency). Android shows a push with a `notification` block by itself,
/// and other data-only types stay silent, so this returns false for
/// anything else.
///
/// Used by the foreground handler (after its recipient and duplicate
/// checks) and by the background handler, which runs without a session and
/// cannot check `recipient_user_id`; the app deletes its FCM token at every
/// sign-out and account switch, so a previous account's pushes do not
/// reach this device.
Future<bool> showDataOnlySosFallback(
  PushMessage message,
  LocalNotificationPresenter presenter,
) async {
  if (message.hasNotification) return false;
  final payload = NotificationPayload.fromData(message.data);
  final (channel, title, body) = switch (payload.type) {
    NotificationType.sosAlert => (
      AppNotificationChannel.sosAlerts,
      sosFallbackTitle,
      sosFallbackBody,
    ),
    NotificationType.sosAcknowledged => (
      AppNotificationChannel.general,
      sosAcknowledgedFallbackTitle,
      sosAcknowledgedFallbackBody,
    ),
    _ => (null, null, null),
  };
  if (channel == null) return false;
  await presenter.show(
    id: (message.messageId ?? payload.encode()).hashCode & 0x7fffffff,
    channel: channel,
    title: title,
    body: body,
    payload: payload.encode(),
  );
  return true;
}
