import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../domain/push_message.dart';

/// Boundary around Firebase Cloud Messaging. Abstracted so the controller
/// can be tested with a fake instead of a real Firebase app.
abstract class PushMessagingClient {
  /// `android` / `ios` — sent to the backend alongside the device token.
  String get platform;

  /// True when the OS itself shows a notification that arrives while the
  /// app is in the foreground (iOS, once [configureForegroundPresentation]
  /// has run). When false (Android), the app must display it locally.
  bool get osPresentsForegroundNotifications;

  Future<void> configureForegroundPresentation();

  /// Shows the OS permission prompt if it can still be shown, and returns
  /// the resulting status. Safe to call repeatedly: once answered, it just
  /// returns the current status.
  Future<PushPermissionStatus> requestPermission();

  /// The current permission, WITHOUT prompting (e.g. after the user changed
  /// it in system settings).
  Future<PushPermissionStatus> currentPermission();

  Future<String?> getToken();

  /// Invalidates this install's FCM token so nothing can be delivered to it
  /// any more; the next [getToken] issues a fresh one.
  Future<void> deleteToken();

  Stream<String> get onTokenRefresh;

  /// Messages received while the app is in the foreground.
  Stream<PushMessage> get onForegroundMessage;

  /// The user tapped an OS-displayed notification while the app was in the
  /// background (still running).
  Stream<PushMessage> get onMessageOpenedApp;

  /// The notification whose tap launched the app from a terminated state,
  /// if any.
  Future<PushMessage?> getInitialMessage();
}

class FirebasePushMessagingClient implements PushMessagingClient {
  FirebasePushMessagingClient([FirebaseMessaging? messaging])
    : _messaging = messaging ?? FirebaseMessaging.instance;

  final FirebaseMessaging _messaging;

  @override
  String get platform => defaultTargetPlatform.name.toLowerCase();

  @override
  bool get osPresentsForegroundNotifications =>
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Future<void> configureForegroundPresentation() =>
      _messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

  @override
  Future<PushPermissionStatus> requestPermission() async =>
      _map((await _messaging.requestPermission()).authorizationStatus);

  @override
  Future<PushPermissionStatus> currentPermission() async =>
      _map((await _messaging.getNotificationSettings()).authorizationStatus);

  static PushPermissionStatus _map(AuthorizationStatus status) {
    return switch (status) {
      AuthorizationStatus.authorized => PushPermissionStatus.granted,
      AuthorizationStatus.provisional => PushPermissionStatus.provisional,
      AuthorizationStatus.denied ||
      AuthorizationStatus.deniedPermanently => PushPermissionStatus.denied,
      AuthorizationStatus.notDetermined => PushPermissionStatus.notDetermined,
    };
  }

  @override
  Future<String?> getToken() => _messaging.getToken();

  @override
  Future<void> deleteToken() => _messaging.deleteToken();

  @override
  Stream<String> get onTokenRefresh => _messaging.onTokenRefresh;

  @override
  Stream<PushMessage> get onForegroundMessage =>
      FirebaseMessaging.onMessage.map(_toPushMessage);

  @override
  Stream<PushMessage> get onMessageOpenedApp =>
      FirebaseMessaging.onMessageOpenedApp.map(_toPushMessage);

  @override
  Future<PushMessage?> getInitialMessage() async {
    final message = await _messaging.getInitialMessage();
    return message == null ? null : _toPushMessage(message);
  }

  static PushMessage _toPushMessage(RemoteMessage message) => PushMessage(
    messageId: message.messageId,
    title: message.notification?.title,
    body: message.notification?.body,
    data: message.data,
  );
}
