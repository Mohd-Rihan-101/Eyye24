import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../auth/presentation/providers/auth_session_state.dart';
import '../../../auth/presentation/providers/logout_hooks.dart';
import '../../data/device_registration_store.dart';
import '../../data/device_token_remote_data_source.dart';
import '../../data/sos_push_fallback.dart';
import '../../domain/notification_payload.dart';
import '../../domain/push_message.dart';
import '../../../sos/presentation/providers/sos_acknowledgement_events.dart';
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

  /// Foreground SOS pushes that arrived while the session was still being
  /// restored (user not known yet). Replayed through the normal checks once
  /// a user is signed in; dropped on sign-out. Bounded.
  final List<PushMessage> _heldSos = [];
  static const int _maxHeldSos = 5;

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

  /// "Register again" in Settings: sends `POST /devices/register` once even
  /// if this token is already recorded as registered, so a record the
  /// server dropped is restored. Only from a user tap; never repeated
  /// automatically. If the server answers with a new record id, the old one
  /// is deleted as on a token refresh, so no duplicate record stays.
  Future<void> registerAgain() async {
    if (_activeUserId == null || state.isRegistering) return;
    state = state.copyWith(isRegistering: true);
    try {
      await _enqueue(() => _syncToken(force: true));
    } finally {
      if (ref.mounted) state = state.copyWith(isRegistering: false);
    }
  }

  /// Re-reads, without prompting, what this phone allows: the notification
  /// permission, Android's app switch, the SOS channel, and whether FCM has
  /// a token (yes/no only; the token is never kept, shown or logged).
  /// Called after sign-in, on app resume and when the Notifications settings
  /// open. Does nothing before [start] or while signed out.
  /// [includePermission] is false right after sign-in, where the prompt
  /// itself has just reported the permission.
  Future<void> refreshDeliveryHealth({bool includePermission = true}) async {
    if (!_started || _activeUserId == null) return;
    final messaging = ref.read(pushMessagingClientProvider);
    try {
      final permission = includePermission
          ? await messaging.currentPermission()
          : null;
      final check = await ref
          .read(localNotificationPresenterProvider)
          .checkDelivery();
      bool? hasToken;
      try {
        final token = await messaging.getToken();
        hasToken = token != null && token.isNotEmpty;
      } catch (_) {
        hasToken = false;
      }
      if (!ref.mounted || _activeUserId == null) return;
      state = state.copyWith(
        permission: permission,
        appNotificationsEnabled: check.appEnabled,
        sosChannel: check.sosChannel,
        hasToken: hasToken,
      );
    } catch (error, stackTrace) {
      AppLogger.error(
        'Could not check notification settings.',
        error,
        stackTrace,
      );
    }
  }

  /// Shows a LOCAL test notification on the SOS channel, so the sound,
  /// vibration and heads-up display can be checked on this phone. Nothing is
  /// sent to the server or to FCM, and nobody is alerted.
  Future<void> showTestSosNotification() {
    return ref
        .read(localNotificationPresenterProvider)
        .show(
          id: 0x5e5,
          channel: AppNotificationChannel.sosAlerts,
          title: 'Test SOS alert',
          body: 'This is a test on this phone only. Nobody was alerted.',
          payload: '{"type":"eyye24_local_test"}',
        );
  }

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
    final registeredAt = _registration?.registeredAt;
    state = registeredAt == null
        ? state.copyWith(clearLastRegisteredAt: true)
        : state.copyWith(lastRegisteredAt: registeredAt);
    _replayHeldSos();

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
    unawaited(refreshDeliveryHealth(includePermission: false));
  }

  Future<void> _onSignedOut() async {
    _activeUserId = null;
    _registration = null;
    _handledMessageIds.clear();
    _heldSos.clear();
    if (_mayHaveToken) await _invalidateToken();
    state = state.copyWith(
      tokenSync: DeviceTokenSyncStatus.idle,
      clearLastRegisteredAt: true,
    );
  }

  void _replayHeldSos() {
    if (_heldSos.isEmpty) return;
    final held = [..._heldSos];
    _heldSos.clear();
    held.forEach(_onForegroundMessage);
  }

  /// The session is still being restored or could not be checked: the user
  /// may well be signed in, so an SOS is held rather than dropped.
  bool get _sessionUndecided => switch (ref.read(authSessionProvider).status) {
    AuthSessionStatus.unknown ||
    AuthSessionStatus.restoring ||
    AuthSessionStatus.restoreFailed => true,
    _ => false,
  };

  Future<void> _invalidateToken() async {
    _registration = null;
    try {
      await ref.read(pushMessagingClientProvider).deleteToken();
      _mayHaveToken = false;
    } catch (error, stackTrace) {
      _fail('Could not reset the notification token.', error, stackTrace);
    }
  }

  Future<void> _syncToken({String? refreshedToken, bool force = false}) async {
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
    state = state.copyWith(hasToken: true);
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
    if (!force && previous != null && previous.token == token) {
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

    final registeredAt = ref.read(pushClockProvider)().toUtc();
    final registration = DeviceRegistration(
      deviceId: deviceId,
      token: token,
      registeredAt: registeredAt,
    );
    _registration = registration;
    await ref.read(deviceRegistrationStoreProvider).write(userId, registration);
    state = state.copyWith(
      tokenSync: DeviceTokenSyncStatus.registered,
      lastRegisteredAt: registeredAt,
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
    if (userId == null) {
      // The session may still be restoring (e.g. a push at app start): an
      // SOS is held and replayed once a user is known, then checked like
      // any other message. Anything else, or a signed-out device, is never
      // shown.
      if (payload.type == NotificationType.sosAlert &&
          _sessionUndecided &&
          _heldSos.length < _maxHeldSos) {
        _heldSos.add(message);
      }
      return;
    }
    // Addressed to another account: a leftover from a previous session on
    // this device — never shown to the current user.
    final recipient = payload.recipientUserId;
    if (recipient != null && recipient != userId) return;

    final messageId = message.messageId;
    if (messageId != null && !_handledMessageIds.add(messageId)) return;

    // Someone acknowledged this user's SOS: the open alert and the Home
    // banner ask the server again (nothing in the push is shown as proof).
    if (payload.type == NotificationType.sosAcknowledged) {
      ref.read(sosAcknowledgementEventsProvider.notifier).report(payload);
    }

    if (!message.hasNotification) {
      // Data-only: nothing to display, except an SOS, which is shown on the
      // SOS channel with fixed app text (not listed: the server inbox has
      // its own record of it).
      unawaited(
        showDataOnlySosFallback(
          message,
          ref.read(localNotificationPresenterProvider),
        ).catchError((Object error, StackTrace stackTrace) {
          _fail('Could not display a notification.', error, stackTrace);
          return false;
        }),
      );
      return;
    }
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
