import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../../../core/utils/app_logger.dart';
import '../../../firebase_options.dart';

/// Entry point FCM calls for a message that arrives while the app is in the
/// background or terminated. Runs in its own isolate: no providers, no UI,
/// no navigation.
///
/// It intentionally displays nothing. A message with a `notification` block
/// is already shown by the OS in this state, so showing it again here would
/// duplicate it. Data-only messages are therefore silent in the background —
/// see docs/FCM_BACKEND_CONTRACT.md for the message shape the backend must
/// send.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  AppLogger.debug(
    'Background push received (type: ${message.data['type'] ?? 'none'}).',
  );
}
