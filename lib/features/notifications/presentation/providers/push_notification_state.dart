import '../../data/local_notification_presenter.dart';
import '../../domain/push_message.dart';

/// Where this device's FCM token stands with the backend.
enum DeviceTokenSyncStatus {
  /// Nothing attempted yet, or nobody is signed in.
  idle,

  /// A token exists but the backend has not published device-token
  /// endpoints yet, so it could not be registered. Pushes addressed to this
  /// user will NOT reach this device until that is done.
  awaitingBackendContract,

  /// The backend accepted the current token for the signed-in user.
  registered,

  /// Obtaining the token or registering it failed — see
  /// [PushNotificationState.error]. Retried on the next app start, token
  /// refresh or sign-in, or via `retryTokenSync()` / `registerAgain()`.
  failed,
}

class PushNotificationState {
  const PushNotificationState({
    this.permission = PushPermissionStatus.notDetermined,
    this.tokenSync = DeviceTokenSyncStatus.idle,
    this.error,
    this.appNotificationsEnabled,
    this.sosChannel = SosChannelCheck.unknown,
    this.hasToken,
    this.lastRegisteredAt,
    this.isRegistering = false,
  });

  final PushPermissionStatus permission;
  final DeviceTokenSyncStatus tokenSync;

  /// The most recent push-setup failure, if any. Never contains the token.
  final String? error;

  /// Android's "show notifications" switch for the whole app; null when not
  /// checked or not reported.
  final bool? appNotificationsEnabled;

  final SosChannelCheck sosChannel;

  /// Whether FCM gave this device a token (the token itself is never kept
  /// in state, shown or logged). Null = not checked.
  final bool? hasToken;

  /// When the backend last accepted this device's token for the signed-in
  /// user, as recorded on this device. Null = unknown (e.g. registered by
  /// an app version that did not record it).
  final DateTime? lastRegisteredAt;

  /// A manual "Register again" is running.
  final bool isRegistering;

  /// Something on this phone stops alerts from being shown or delivered:
  /// permission denied, app notifications off, the SOS channel turned off,
  /// or registration failed. Drives the "notifications are off" warning.
  bool get hasDeliveryProblem =>
      permission == PushPermissionStatus.denied ||
      appNotificationsEnabled == false ||
      sosChannel == SosChannelCheck.blocked ||
      tokenSync == DeviceTokenSyncStatus.failed;

  PushNotificationState copyWith({
    PushPermissionStatus? permission,
    DeviceTokenSyncStatus? tokenSync,
    String? error,
    bool clearError = false,
    bool? appNotificationsEnabled,
    SosChannelCheck? sosChannel,
    bool? hasToken,
    DateTime? lastRegisteredAt,
    bool clearLastRegisteredAt = false,
    bool? isRegistering,
  }) {
    return PushNotificationState(
      permission: permission ?? this.permission,
      tokenSync: tokenSync ?? this.tokenSync,
      error: clearError ? null : (error ?? this.error),
      appNotificationsEnabled:
          appNotificationsEnabled ?? this.appNotificationsEnabled,
      sosChannel: sosChannel ?? this.sosChannel,
      hasToken: hasToken ?? this.hasToken,
      lastRegisteredAt: clearLastRegisteredAt
          ? null
          : (lastRegisteredAt ?? this.lastRegisteredAt),
      isRegistering: isRegistering ?? this.isRegistering,
    );
  }
}
