import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/app_constants.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/location/presentation/providers/location_providers.dart';
import 'features/location/presentation/providers/location_tracking_controller.dart';
import 'features/notifications/data/firebase_background_handler.dart';
import 'features/notifications/presentation/providers/push_notification_controller.dart';
import 'features/notifications/presentation/widgets/inbox_resume_refresher.dart';
import 'features/sos/presentation/providers/sos_api_providers.dart';
import 'features/sos/presentation/providers/sos_location_upload_controller.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

  // The container is created here (rather than by a ProviderScope) so push
  // notifications can start listening before the first frame — a tap that
  // launched the app must not be missed. Not awaited: startup never waits
  // on, or fails because of, push setup.
  final container = ProviderContainer();
  unawaited(
    container.read(pushNotificationControllerProvider.notifier).start(),
  );
  // Live location sharing follows the signed-in session app-wide. It never
  // starts tracking on its own: only a choice the user made on this device,
  // still enabled on the server, resumes it.
  if (container.read(locationApiEnabledProvider)) {
    container.read(locationTrackingControllerProvider.notifier).start();
  }
  // While an SOS this user raised is active, its Safe Circle gets their
  // position, whether or not normal sharing is on. Listened to for the life
  // of the app: Riverpod pauses a provider that nothing listens to any more.
  if (container.read(sosApiEnabledProvider)) {
    container.listen(sosLocationUploadProvider, (_, _) {});
    container.read(sosLocationUploadProvider.notifier).start();
  }
  runApp(
    UncontrolledProviderScope(container: container, child: const EyyeApp()),
  );
}

class EyyeApp extends ConsumerWidget {
  const EyyeApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(goRouterProvider);

    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      routerConfig: router,
      builder: (context, child) =>
          InboxResumeRefresher(child: child ?? const SizedBox.shrink()),
    );
  }
}
