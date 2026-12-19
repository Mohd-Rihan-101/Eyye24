import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../../../core/utils/app_logger.dart';
import '../../../firebase_options.dart';
import '../domain/push_message.dart';
import 'local_notification_presenter.dart';
import 'sos_push_fallback.dart';

/// Entry point FCM calls for a message that arrives while the app is in the
/// background or terminated. Runs in its own isolate: no providers, no UI,
/// no navigation.
///
/// A message with a `notification` block is already shown by the OS in this
/// state, so nothing is shown again here. The one exception is a DATA-ONLY
/// SOS: Android would show nothing at all, so it is shown on the SOS channel
/// with fixed app text ([showDataOnlySosFallback]). Other data-only messages
/// stay silent — see docs/FCM_BACKEND_CONTRACT.md for the message shape the
/// backend must send.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  AppLogger.debug(
    'Background push received (type: ${message.data['type'] ?? 'none'}).',
  );
  if (message.notification != null) return;
  try {
    final presenter = FlutterLocalNotificationPresenter();
    // Creates the channels if needed. A tap launches the app, which reads
    // the launch payload (PushNotificationController.start).
    await presenter.initialize(onTap: (_) {});
    await showDataOnlySosFallback(
      PushMessage(messageId: message.messageId, data: message.data),
      presenter,
    );
  } catch (error, stackTrace) {
    AppLogger.error('Could not show a data-only SOS.', error, stackTrace);
  }
}
