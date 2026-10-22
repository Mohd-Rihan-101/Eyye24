import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../auth/presentation/providers/auth_session_state.dart';
import '../../../auth/presentation/providers/logout_hooks.dart';
import '../../data/device_registration_store.dart';
import '../../data/device_token_remote_data_source.dart';
import '../../domain/notification_payload.dart';
import '../../domain/push_message.dart';
import '../notification_tap_router.dart';
import 'notification_center_controller.dart';
import 'notification_providers.dart';
import 'push_notification_state.dart';

/// Owns push notifications end to end: permission, the FCM token and its
/// registration against the signed-in user, displaying foreground messages,
/// and handing notification taps to [NotificationTapRouter].
///
/// Token lifecycle, all driven by [authSessionProvider]:
///  * sign-in / restored session -> ask permission, fetch the token,
///    register it for that user (skipped when this installation already
///    registered that same token for that user — see
///    [DeviceRegistrationStore]);
///  * token refreshed by FCM -> register the new token; if the backend
///    answers with a different device id, delete the old record;
///  * logout -> delete this installation's device record on the backend
///    while the bearer token is still valid ([unregisterBeforeLogout]),
///    then delete the FCM token;
///  * session expired (401) or account switch -> delete the FCM token. The
///    backend record can't be deleted without that user's bearer token, so
///    it stays stored and is deleted the next time that user signs in here.
/// Deleting the token is the safety net: even if the backend never hears
/// about the sign-out, the old token is dead, so the previous user's
/// notifications cannot reach this device, and the next user gets a new one.
///
/// Only ever deletes a device id that `register` returned to this
/// installation for the signed-in user — never one from another account,
/// never "all devices".
class PushNotificationController extends Notifier<PushNotificationState> {
  final List<StreamSubscription<Object?>> _subscriptions = [];
  final Set<String> _handledMessageIds = {};

  /// Token work is serialized so a quick logout -> login can't interleave a
  /// delete with a register.
  Future<void> _queue = Future.value();
  bool _started = false;

  /// The signed-in user the current token belongs to.
  int? _activeUserId;

  /// Whether this install may hold an FCM token that needs invalidating on
  /// sign-out. Starts true: a token from a previous run (e.g. a session
  /// that expired while the app was closed) can't be ruled out, and
  /// deleting a token that doesn't exist is a no-op.
  bool _mayHaveToken = true;

  /// The last signed-in user id seen from the session (null = signed out),
  /// so repeated emissions of the same session don't redo token work.
  int? _seenUserId;
  bool _seenSignedOut = false;

  /// The backend device record this installation holds for [_activeUserId].
  DeviceRegistration? _registration;

  @override
  PushNotificationState build() {
    ref.onDispose(() {
      for (final subscription in _subscriptions) {
        subscription.cancel();
      }
    });
    return const PushNotificationState();
  }

  /// Called once from `main()`, after Firebase Core is initialized. Never
  /// throws: a push-setup failure must not stop the app from starting.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      final messaging = ref.read(pushMessagingClientProvider);
      final local = ref.read(localNotificationPresenterProvider);

      await local.initialize(
        onTap: (payload) => _openFromPayload(NotificationPayload.tryDecode(payload)),
      );
      await messaging.configureForegroundPresentation();

      _subscriptions
        ..add(messaging.onForegroundMessage.listen(_onForegroundMessage))
        ..add(
          messaging.onMessageOpenedApp.listen(
            (message) =>
                _openFromPayload(NotificationPayload.fromData(message.data)),
          ),
        )
        ..add(
          messaging.onTokenRefresh.listen(
            (token) => _enqueue(() => _syncToken(refreshedToken: token)),
            onError: (Object error, StackTrace stackTrace) => _fail(
              'Could not refresh the notification token.',
              error,
              stackTrace,
            ),
          ),
        );

      ref.read(logoutHooksProvider).add(unregisterBeforeLogout);
      ref.listen<AuthSessionState>(
        authSessionProvider,
        (previous, next) => _onSessionChanged(next),
        fireImmediately: true,
      );

      // Launched from a terminated state by tapping a notification: either
      // one the OS displayed (FCM) or one this app displayed itself.
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        _openFromPayload(NotificationPayload.fromData(initialMessage.data));
      } else {
        _openFromPayload(
          NotificationPayload.tryDecode(await local.getLaunchPayload()),
        );
      }
    } catch (error, stackTrace) {
      _fail('Push notifications could not be set up.', error, stackTrace);
    }
  }

  /// Deletes this installation's device record for the signed-in user.
  /// Registered as a logout hook, so `AuthSessionController.logout()` runs
  /// it BEFORE the logout request — the backend needs the still-valid bearer
  /// token to know whose device it is.
  ///
  /// Tried once, without retry: the user is waiting to be signed out. A
  /// failure is reported (state + log) but does not block the logout: the
  /// FCM token is deleted right after sign-out regardless, which stops
  /// delivery, and the stored record is kept so the stale backend row is
  /// deleted the next time this user signs in on this device.
  Future<void> unregisterBeforeLogout() {
    return _enqueue(() async {
      final userId = _activeUserId;
      final registration = _registration;
      final remote = ref.read(deviceTokenRemoteDataSourceProvider);
      if (userId == null || registration == null || remote == null) return;
      try {
        await _deleteDevice(remote, registration.deviceId);
        _registration = null;
        await ref.read(deviceRegistrationStoreProvider).delete(userId);
      } catch (error, stackTrace) {
        _fail(
          'Could not unregister this device from notifications.',
          error,
          stackTrace,
        );
      }
    });
  }

  /// Re-attempts token registration for the signed-in user, e.g. from a
  /// settings screen after [DeviceTokenSyncStatus.failed].
  Future<void> retryTokenSync() => _enqueue(_syncToken);

  void _onSessionChanged(AuthSessionState session) {
    final userId = session.user?.id;
    switch (session.status) {
      case AuthSessionStatus.authenticated when userId != null:
        if (userId == _seenUserId) return;
        _seenUserId = userId;
        _seenSignedOut = false;
        _enqueue(() => _onSignedIn(userId));
      case AuthSessionStatus.unauthenticated:
        if (_seenSignedOut) return;
        _seenUserId = null;
        _seenSignedOut = true;
        _enqueue(_onSignedOut);
      // unknown / restoring / restoreFailed say nothing about who is signed
      // in (a restore can fail offline with a perfectly valid session), so
      // the token is left alone.
      default:
        break;
    }
  }

  Future<void> _onSignedIn(int userId) async {
    if (_activeUserId != null && _activeUserId != userId) {
      // A different account without a logout in between: the current token
      // may still be registered to the previous user, so retire it. That
      // user's backend record can't be deleted with THIS user's bearer
      // token; it stays stored for that user's next sign-in here.
      await _invalidateToken();
    }
    _activeUserId = userId;
    _registration = await ref.read(deviceRegistrationStoreProvider).read(userId);

    try {
      final permission = await ref
          .read(pushMessagingClientProvider)
          .requestPermission();
      state = state.copyWith(permission: permission);
    } catch (error, stackTrace) {
      _fail('Could not request notification permission.', error, stackTrace);
    }
    // Registered even when permission is denied: delivery then resumes on
    // its own if the user later enables notifications in system settings.
    await _syncToken();
  }

  Future<void> _onSignedOut() async {
    _activeUserId = null;
    _registration = null;
    _handledMessageIds.clear();
    if (_mayHaveToken) await _invalidateToken();
    state = state.copyWith(tokenSync: DeviceTokenSyncStatus.idle);
  }

  Future<void> _invalidateToken() async {
    _registration = null;
    try {
      await ref.read(pushMessagingClientProvider).deleteToken();
      _mayHaveToken = false;
    } catch (error, stackTrace) {
      _fail('Could not reset the notification token.', error, stackTrace);
    }
  }

  Future<void> _syncToken({String? refreshedToken}) async {
    final userId = _activeUserId;
    if (userId == null) return;

    final String? token;
    try {
      token =
          refreshedToken ??
          await ref.read(pushMessagingClientProvider).getToken();
    } catch (error, stackTrace) {
      _fail(
        'Could not get a notification token for this device.',
        error,
        stackTrace,
        tokenSync: DeviceTokenSyncStatus.failed,
      );
      return;
    }
    if (token == null || token.isEmpty) {
      _fail(
        'This device did not provide a notification token.',
        null,
        null,
        tokenSync: DeviceTokenSyncStatus.failed,
      );
      return;
    }
    _mayHaveToken = true;
    // The token itself is never logged or printed, in any build.

    final remote = ref.read(deviceTokenRemoteDataSourceProvider);
    if (remote == null) {
      AppLogger.warning(
        'FCM token NOT registered with the backend: the device-token API '
        'contract is not confirmed yet (docs/FCM_BACKEND_CONTRACT.md).',
      );
      state = state.copyWith(
        tokenSync: DeviceTokenSyncStatus.awaitingBackendContract,
      );
      return;
    }

    final previous = _registration;
    if (previous != null && previous.token == token) {
      // Already registered for this user (e.g. a restored session after an
      // app restart): no repeated call.
      state = state.copyWith(
        tokenSync: DeviceTokenSyncStatus.registered,
        clearError: true,
      );
      return;
    }

    final fcmToken = token;
    final String deviceId;
    try {
      // Not idempotent as far as the documented contract says, so only
      // failures where the request was not processed are retried.
      deviceId = await ref
          .read(pushRetryPolicyProvider)
          .run(
            () => remote.register(
              token: fcmToken,
              platform: ref.read(pushMessagingClientProvider).platform,
            ),
            idempotent: false,
          );
    } catch (error, stackTrace) {
      _fail(
        'Could not register this device for notifications.',
        error,
        stackTrace,
        tokenSync: DeviceTokenSyncStatus.failed,
      );
      if (error is UnauthorizedException && error.statusCode == 401) {
        // The bearer token was rejected: same outcome as any other 401.
        await ref.read(authSessionProvider.notifier).expireSession();
      }
      return;
    }

    final registration = DeviceRegistration(deviceId: deviceId, token: token);
    _registration = registration;
    await ref.read(deviceRegistrationStoreProvider).write(userId, registration);
    state = state.copyWith(
      tokenSync: DeviceTokenSyncStatus.registered,
      clearError: true,
    );

    if (previous != null && previous.deviceId != deviceId) {
      // The old token is dead (FCM rotated it, or it was deleted on a
      // logout/expiry whose backend clean-up didn't happen). Its record is
      // this user's own, so it is removed now, with this user's token.
      try {
        await ref
            .read(pushRetryPolicyProvider)
            .run(() => _deleteDevice(remote, previous.deviceId), idempotent: true);
      } catch (error, stackTrace) {
        AppLogger.error(
          'Could not delete this device\'s previous notification record.',
          error,
          stackTrace,
        );
      }
    }
  }

  /// `DELETE /devices/{deviceId}`; a 404 means it is already gone, which is
  /// the outcome wanted.
  Future<void> _deleteDevice(
    DeviceTokenRemoteDataSource remote,
    String deviceId,
  ) async {
    try {
      await remote.unregister(deviceId: deviceId);
    } on ServerException catch (error) {
      if (error.statusCode != 404) rethrow;
    }
  }

  void _onForegroundMessage(PushMessage message) {
    final payload = NotificationPayload.fromData(message.data);
    final userId = _activeUserId;
    // Nobody signed in, or addressed to another account: a leftover from a
    // previous session on this device — never shown to the current user.
    if (userId == null) return;
    final recipient = payload.recipientUserId;
    if (recipient != null && recipient != userId) return;

    final messageId = message.messageId;
    if (messageId != null && !_handledMessageIds.add(messageId)) return;

    if (!message.hasNotification) return; // Data-only: nothing to display.
    // Listed in the in-app Notification Center on every platform, whether or
    // not the OS also presents it.
    ref.read(notificationCenterProvider.notifier).addFromPush(message, payload);
    final messaging = ref.read(pushMessagingClientProvider);
    if (messaging.osPresentsForegroundNotifications) return;

    unawaited(
      ref
          .read(localNotificationPresenterProvider)
          .show(
            id: (messageId ?? payload.encode()).hashCode & 0x7fffffff,
            channel: payload.type == NotificationType.sosAlert
                ? AppNotificationChannel.sosAlerts
                : AppNotificationChannel.general,
            title: message.title,
            body: message.body,
            payload: payload.encode(),
          )
          .catchError((Object error, StackTrace stackTrace) {
            _fail('Could not display a notification.', error, stackTrace);
          }),
    );
  }

  void _openFromPayload(NotificationPayload? payload) {
    if (payload == null) return;
    ref.read(notificationTapRouterProvider).handleTap(payload);
  }

  Future<void> _enqueue(Future<void> Function() task) {
    return _queue = _queue.then((_) => task()).catchError((
      Object error,
      StackTrace stackTrace,
    ) {
      _fail('A notification setup step failed.', error, stackTrace);
    });
  }

  void _fail(
    String message,
    Object? error,
    StackTrace? stackTrace, {
    DeviceTokenSyncStatus? tokenSync,
  }) {
    AppLogger.error(message, error, stackTrace);
    state = state.copyWith(tokenSync: tokenSync, error: message);
  }
}

final pushNotificationControllerProvider =
    NotifierProvider<PushNotificationController, PushNotificationState>(
      PushNotificationController.new,
    );
