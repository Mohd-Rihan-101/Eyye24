import '../domain/notification_payload.dart';
import '../domain/push_message.dart';
import 'local_notification_presenter.dart';

/// Fixed app text for an SOS push that arrived WITHOUT a `notification`
/// block (data-only). Never taken from the message: data values are only
/// used to choose the screen a tap opens.
const sosFallbackTitle = 'Emergency alert';
const sosFallbackBody = 'A Safe Circle member needs help. Tap to open.';

/// Shows a data-only SOS push on the SOS channel. Android shows a push with
/// a `notification` block by itself, and other data-only types stay silent,
/// so this returns false for anything but a data-only SOS.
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
  if (payload.type != NotificationType.sosAlert) return false;
  await presenter.show(
    id: (message.messageId ?? payload.encode()).hashCode & 0x7fffffff,
    channel: AppNotificationChannel.sosAlerts,
    title: sosFallbackTitle,
    body: sosFallbackBody,
    payload: payload.encode(),
  );
  return true;
}
