import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../domain/push_message.dart';

/// Displays notifications the OS won't display by itself — on Android, an
/// FCM message that arrives while the app is in the foreground. Abstracted
/// so tests can record what would have been shown.
abstract class LocalNotificationPresenter {
  /// Creates the Android channels and wires [onTap], which receives the
  /// payload string passed to [show] when the user taps that notification.
  Future<void> initialize({required void Function(String? payload) onTap});

  /// The payload of the locally displayed notification whose tap launched
  /// the app from a terminated state, if that is how it was launched.
  Future<String?> getLaunchPayload();

  Future<void> show({
    required int id,
    required AppNotificationChannel channel,
    required String payload,
    String? title,
    String? body,
  });
}

class FlutterLocalNotificationPresenter implements LocalNotificationPresenter {
  FlutterLocalNotificationPresenter([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  /// Monochrome status-bar icon: res/drawable/ic_stat_notification.xml.
  static const _androidIcon = 'ic_stat_notification';

  @override
  Future<void> initialize({
    required void Function(String? payload) onTap,
  }) async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(_androidIcon),
        // Permission is requested through FCM (see PushMessagingClient), not
        // by this plugin, so the prompt is never shown twice.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) => onTap(response.payload),
    );

    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    for (final channel in AppNotificationChannel.values) {
      await android?.createNotificationChannel(
        AndroidNotificationChannel(
          channel.id,
          channel.name,
          description: channel.description,
          importance: _importance(channel),
        ),
      );
    }
  }

  @override
  Future<String?> getLaunchPayload() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details == null || !details.didNotificationLaunchApp) return null;
    return details.notificationResponse?.payload;
  }

  @override
  Future<void> show({
    required int id,
    required AppNotificationChannel channel,
    required String payload,
    String? title,
    String? body,
  }) => _plugin.show(
    id: id,
    title: title,
    body: body,
    payload: payload,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        channel.id,
        channel.name,
        channelDescription: channel.description,
        importance: _importance(channel),
        priority: channel == AppNotificationChannel.sosAlerts
            ? Priority.max
            : Priority.high,
        category: channel == AppNotificationChannel.sosAlerts
            ? AndroidNotificationCategory.alarm
            : null,
      ),
    ),
  );

  static Importance _importance(AppNotificationChannel channel) =>
      switch (channel) {
        AppNotificationChannel.general => Importance.high,
        AppNotificationChannel.sosAlerts => Importance.max,
      };
}
