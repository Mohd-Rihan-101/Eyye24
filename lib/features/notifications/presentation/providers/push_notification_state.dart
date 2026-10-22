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
  /// refresh or sign-in, or via `retryTokenSync()`.
  failed,
}

class PushNotificationState {
  const PushNotificationState({
    this.permission = PushPermissionStatus.notDetermined,
    this.tokenSync = DeviceTokenSyncStatus.idle,
    this.error,
  });

  final PushPermissionStatus permission;
  final DeviceTokenSyncStatus tokenSync;

  /// The most recent push-setup failure, if any. Never contains the token.
  final String? error;

  PushNotificationState copyWith({
    PushPermissionStatus? permission,
    DeviceTokenSyncStatus? tokenSync,
    String? error,
    bool clearError = false,
  }) {
    return PushNotificationState(
      permission: permission ?? this.permission,
      tokenSync: tokenSync ?? this.tokenSync,
      error: clearError ? null : (error ?? this.error),
    );
  }
}
