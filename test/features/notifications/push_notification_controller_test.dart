import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/retry_policy.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/notifications/data/device_registration_store.dart';
import 'package:eyye24_app/features/notifications/domain/notification_payload.dart';
import 'package:eyye24_app/features/notifications/domain/push_message.dart';
import 'package:eyye24_app/features/notifications/domain/app_notification.dart';
import 'package:eyye24_app/features/notifications/presentation/notification_tap_router.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_center_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/push_notification_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/push_notification_state.dart';

import '../../support/demo_test_doubles.dart' show FakeLocalStore;
import '../auth/test_doubles.dart';
import 'notification_test_doubles.dart';

const _otherUser = AuthUser(id: 2, mobile: '+919000000002', name: 'Ravi');

/// Everything a test needs: the fakes, plus a started controller.
class _Harness {
  final messaging = FakePushMessagingClient();
  final local = FakeLocalNotificationPresenter();
  final taps = RecordingTapRouter();
  final authRemote = FakeAuthRemoteDataSource();
  final authLocal = FakeAuthLocalStorage();

  /// Survives a [restart], like secure storage survives an app restart.
  final store = FakeLocalStore();

  /// Every wait the retry policy asked for.
  final retryDelays = <Duration>[];
  late ProviderContainer container;

  /// [backend] null = the device-token API contract is not confirmed yet.
  Future<void> start({FakeDeviceTokenRemoteDataSource? backend}) async {
    container = ProviderContainer(
      overrides: [
        authRemoteDataSourceProvider.overrideWithValue(authRemote),
        authLocalStorageProvider.overrideWithValue(authLocal),
        localStoreProvider.overrideWithValue(store),
        pushMessagingClientProvider.overrideWithValue(messaging),
        localNotificationPresenterProvider.overrideWithValue(local),
        deviceTokenRemoteDataSourceProvider.overrideWithValue(backend),
        notificationTapRouterProvider.overrideWithValue(taps),
        pushRetryPolicyProvider.overrideWithValue(
          RetryPolicy(sleep: (delay) async => retryDelays.add(delay)),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(pushNotificationControllerProvider.notifier).start();
    await pumpEventQueue();
  }

  PushNotificationState get state =>
      container.read(pushNotificationControllerProvider);

  NotificationCenterState get center =>
      container.read(notificationCenterProvider);

  AuthSessionController get session =>
      container.read(authSessionProvider.notifier);

  /// A cold start: a fresh container, same device storage and FCM token.
  Future<void> restart({FakeDeviceTokenRemoteDataSource? backend}) async {
    container.dispose();
    await start(backend: backend);
  }

  Future<void> signIn([AuthUser user = testAuthUserComplete]) async {
    session.setAuthenticated(user: user, isProfileComplete: true);
    await pumpEventQueue();
  }
}

void main() {
  group('permission', () {
    test('is not requested until a user is signed in', () async {
      final h = _Harness();
      await h.start();

      expect(h.messaging.requestPermissionCount, 0);
      expect(h.state.permission, PushPermissionStatus.notDetermined);
    });

    test('granted is recorded after sign-in', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();

      expect(h.messaging.requestPermissionCount, 1);
      expect(h.state.permission, PushPermissionStatus.granted);
      expect(h.state.permission.canShowNotifications, isTrue);
    });

    test('denied is recorded, and the token is still registered so delivery '
        'resumes if the user enables notifications later', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness()
        ..messaging.permissionResult = PushPermissionStatus.denied;
      await h.start(backend: backend);
      await h.signIn();

      expect(h.state.permission, PushPermissionStatus.denied);
      expect(h.state.permission.canShowNotifications, isFalse);
      expect(backend.calls, ['register:token-1']);
    });

    test('provisional (iOS) counts as able to show notifications', () async {
      final h = _Harness()
        ..messaging.permissionResult = PushPermissionStatus.provisional;
      await h.start();
      await h.signIn();

      expect(h.state.permission, PushPermissionStatus.provisional);
      expect(h.state.permission.canShowNotifications, isTrue);
    });

    test('the same session emitting again does not re-prompt', () async {
      final h = _Harness()
        ..authRemote.fetchMeImpl = () async =>
            MeResult(user: testAuthUserComplete, isProfileComplete: true);
      await h.start();
      await h.signIn();
      await h.session.refreshCurrentUser();
      await pumpEventQueue();

      expect(h.messaging.requestPermissionCount, 1);
    });
  });

  group('token registration', () {
    test('without a confirmed backend contract nothing is sent and the state '
        'says so', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();

      expect(h.state.tokenSync, DeviceTokenSyncStatus.awaitingBackendContract);
    });

    test('nothing is registered while signed out', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness();
      await h.start(backend: backend);

      expect(backend.calls, isEmpty);
      expect(h.state.tokenSync, DeviceTokenSyncStatus.idle);
    });

    test('the token is registered for the signed-in user', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness();
      await h.start(backend: backend);
      await h.signIn();

      expect(backend.calls, ['register:token-1']);
      expect(h.state.tokenSync, DeviceTokenSyncStatus.registered);
      expect(h.state.error, isNull);
    });

    test(
      'a backend failure is surfaced, not swallowed, and can be retried',
      () async {
        final backend = FakeDeviceTokenRemoteDataSource()
          ..registerError = const ServerException('boom', statusCode: 500);
        final h = _Harness();
        await h.start(backend: backend);
        await h.signIn();

        expect(h.state.tokenSync, DeviceTokenSyncStatus.failed);
        expect(h.state.error, isNotNull);

        backend.registerError = null;
        await h.container
            .read(pushNotificationControllerProvider.notifier)
            .retryTokenSync();

        expect(backend.calls, ['register:token-1', 'register:token-1']);
        expect(h.state.tokenSync, DeviceTokenSyncStatus.registered);
        expect(h.state.error, isNull);
      },
    );

    test('failing to obtain a token is surfaced as failed', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness()..messaging.getTokenError = StateError('no APNs');
      await h.start(backend: backend);
      await h.signIn();

      expect(backend.calls, isEmpty);
      expect(h.state.tokenSync, DeviceTokenSyncStatus.failed);
      expect(h.state.error, isNotNull);
    });

    test('a refreshed token replaces the registered one', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness();
      await h.start(backend: backend);
      await h.signIn();

      h.messaging.emitTokenRefresh('token-rotated');
      await pumpEventQueue();

      // New token first, then the old record — by the id the backend
      // returned for it, never by token.
      expect(backend.calls, [
        'register:token-1',
        'register:token-rotated',
        'unregister:id-token-1',
      ]);
      expect(h.state.tokenSync, DeviceTokenSyncStatus.registered);
    });

    test('a refreshed token that the backend upserts into the same record '
        'deletes nothing', () async {
      final backend = FakeDeviceTokenRemoteDataSource()
        ..deviceIdFor = (_) => 'id-1';
      final h = _Harness();
      await h.start(backend: backend);
      await h.signIn();

      h.messaging.emitTokenRefresh('token-rotated');
      await pumpEventQueue();

      expect(backend.calls, ['register:token-1', 'register:token-rotated']);
      expect(h.state.tokenSync, DeviceTokenSyncStatus.registered);
    });

    test('the device id is stored for the signed-in user; the record never '
        'prints its token', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness();
      await h.start(backend: backend);
      await h.signIn();

      expect(h.store.values.keys, [
        'eyye24_push_device_${testAuthUserComplete.id}',
      ]);
      final saved = await DeviceRegistrationStore(
        h.store,
      ).read(testAuthUserComplete.id);
      expect(saved?.deviceId, 'id-token-1');
      expect(saved.toString(), 'DeviceRegistration(deviceId: id-token-1)');
    });

    test('a restored session with the same token after an app restart makes '
        'no repeated register call', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness();
      await h.start(backend: backend);
      await h.signIn();
      await h.restart(backend: backend);

      await h.signIn();

      expect(backend.calls, ['register:token-1']);
      expect(h.state.tokenSync, DeviceTokenSyncStatus.registered);
    });

    test('after an app restart, logout deletes the stored device id', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness();
      await h.start(backend: backend);
      await h.signIn();
      await h.restart(backend: backend);
      await h.signIn();

      await h.session.logout();
      await pumpEventQueue();

      expect(backend.calls, ['register:token-1', 'unregister:id-token-1']);
      expect(h.store.values, isEmpty);
    });

    test('a network failure is retried a bounded number of times', () async {
      final backend = FakeDeviceTokenRemoteDataSource()
        ..registerFailures.addAll([
          const NetworkException('offline'),
          const NetworkException('offline'),
        ]);
      final h = _Harness();
      await h.start(backend: backend);
      await h.signIn();

      expect(backend.calls, List.filled(3, 'register:token-1'));
      expect(h.retryDelays, const [Duration(seconds: 2), Duration(seconds: 4)]);
      expect(h.state.tokenSync, DeviceTokenSyncStatus.registered);
    });

    test('a persistent network failure gives up after 3 attempts and is '
        'reported', () async {
      final backend = FakeDeviceTokenRemoteDataSource()
        ..registerError = const NetworkException('offline');
      final h = _Harness();
      await h.start(backend: backend);
      await h.signIn();

      expect(backend.calls, hasLength(3));
      expect(h.state.tokenSync, DeviceTokenSyncStatus.failed);
      expect(h.store.values, isEmpty);
    });

    test('429 waits for the server\'s retry_after before retrying', () async {
      final backend = FakeDeviceTokenRemoteDataSource()
        ..registerFailures.add(
          const ServerException(
            'Slow down',
            statusCode: 429,
            retryAfterSeconds: 7,
          ),
        );
      final h = _Harness();
      await h.start(backend: backend);
      await h.signIn();

      expect(h.retryDelays, const [Duration(seconds: 7)]);
      expect(backend.calls, hasLength(2));
      expect(h.state.tokenSync, DeviceTokenSyncStatus.registered);
    });

    test('a timeout or 500 on register is NOT retried (it may have been '
        'processed)', () async {
      for (final error in const <Object>[
        RequestTimeoutException('timed out'),
        ServerException('boom', statusCode: 500),
      ]) {
        final backend = FakeDeviceTokenRemoteDataSource()
          ..registerError = error;
        final h = _Harness();
        await h.start(backend: backend);
        await h.signIn();

        expect(backend.calls, ['register:token-1'], reason: '$error');
        expect(h.state.tokenSync, DeviceTokenSyncStatus.failed);
      }
    });

    test('403 / 404 / 409 / 422 on register are reported without retry and '
        'keep the session', () async {
      for (final error in const <Object>[
        UnauthorizedException('Forbidden', statusCode: 403),
        ServerException('Not found', statusCode: 404),
        ServerException('Conflict', statusCode: 409),
        ValidationException('The token field is required.'),
      ]) {
        final backend = FakeDeviceTokenRemoteDataSource()
          ..registerError = error;
        final h = _Harness();
        await h.start(backend: backend);
        await h.signIn();

        expect(backend.calls, hasLength(1), reason: '$error');
        expect(h.state.tokenSync, DeviceTokenSyncStatus.failed);
        expect(h.container.read(authSessionProvider).user, isNotNull);
      }
    });

    test(
      '401 on register expires the session and deletes the FCM token',
      () async {
        final backend = FakeDeviceTokenRemoteDataSource()
          ..registerError = const UnauthorizedException(
            'Unauthenticated.',
            statusCode: 401,
          );
        final h = _Harness();
        h.authLocal.token = 'stale';
        await h.start(backend: backend);
        await h.signIn();
        await pumpEventQueue();

        expect(backend.calls, ['register:token-1']);
        expect(h.container.read(authSessionProvider).user, isNull);
        expect(h.authLocal.token, isNull);
        expect(h.messaging.deleteTokenCount, greaterThanOrEqualTo(1));
      },
    );

    test('a token refresh while signed out registers nothing', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness();
      await h.start(backend: backend);

      h.messaging.emitTokenRefresh('token-rotated');
      await pumpEventQueue();

      expect(backend.calls, isEmpty);
    });
  });

  group('logout and account switching', () {
    test('logout unregisters BEFORE the logout request, then deletes the '
        'FCM token', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness();
      h.authRemote.logoutImpl = () async => backend.calls.add('auth-logout');
      await h.start(backend: backend);
      await h.signIn();
      final deletesBefore = h.messaging.deleteTokenCount;

      await h.session.logout();
      await pumpEventQueue();

      expect(backend.calls, [
        'register:token-1',
        'unregister:id-token-1',
        'auth-logout',
      ]);
      expect(h.messaging.deleteTokenCount, deletesBefore + 1);
      expect(h.state.tokenSync, DeviceTokenSyncStatus.idle);
      expect(h.store.values, isEmpty);
    });

    test('logout treats 404 (already deleted) as done', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness();
      await h.start(backend: backend);
      await h.signIn();
      backend.unregisterError = const ServerException('Gone', statusCode: 404);

      await h.session.logout();
      await pumpEventQueue();

      expect(h.store.values, isEmpty);
      expect(h.state.error, isNull);
    });

    test(
      'a failed logout unregister keeps the record, and the same user\'s '
      'next sign-in deletes that stale record with their own token',
      () async {
        final backend = FakeDeviceTokenRemoteDataSource();
        final h = _Harness();
        await h.start(backend: backend);
        await h.signIn();
        backend.unregisterError = const NetworkException('offline');
        await h.session.logout();
        await pumpEventQueue();
        expect(h.store.values, isNotEmpty);

        backend
          ..unregisterError = null
          ..calls.clear();
        await h.signIn();

        expect(backend.calls, ['register:token-2', 'unregister:id-token-1']);
        final saved = await DeviceRegistrationStore(
          h.store,
        ).read(testAuthUserComplete.id);
        expect(saved?.deviceId, 'id-token-2');
      },
    );

    test(
      'logout is not delayed by retries: the unregister is tried once',
      () async {
        final backend = FakeDeviceTokenRemoteDataSource();
        final h = _Harness();
        await h.start(backend: backend);
        await h.signIn();
        backend.unregisterError = const NetworkException('offline');

        await h.session.logout();
        await pumpEventQueue();

        expect(
          backend.calls.where((c) => c.startsWith('unregister:')),
          hasLength(1),
        );
        expect(h.retryDelays, isEmpty);
      },
    );

    test('a failed unregister does not block logout; the token is still '
        'deleted and the failure is reported', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness();
      await h.start(backend: backend);
      await h.signIn();
      backend.unregisterError = const NetworkException('offline');
      final deletesBefore = h.messaging.deleteTokenCount;

      await h.session.logout();
      await pumpEventQueue();

      expect(h.authRemote.logoutCallCount, 1);
      expect(h.authLocal.token, isNull);
      expect(h.messaging.deleteTokenCount, deletesBefore + 1);
      expect(h.state.error, isNotNull);
    });

    test('an expired session deletes the FCM token (no bearer token left to '
        'unregister with)', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness();
      await h.start(backend: backend);
      await h.signIn();
      final deletesBefore = h.messaging.deleteTokenCount;

      await h.session.expireSession();
      await pumpEventQueue();

      expect(backend.calls, ['register:token-1']);
      expect(h.messaging.deleteTokenCount, deletesBefore + 1);
    });

    test(
      'the next account on the same device gets a different token',
      () async {
        final backend = FakeDeviceTokenRemoteDataSource();
        final h = _Harness();
        await h.start(backend: backend);
        await h.signIn();
        await h.session.logout();
        await pumpEventQueue();

        final firstUserToken = backend.calls.first.split(':').last;
        backend.calls.clear();
        await h.signIn(_otherUser);

        expect(backend.calls, hasLength(1));
        expect(backend.calls.single, startsWith('register:'));
        expect(backend.calls.single, isNot('register:$firstUserToken'));
      },
    );

    test(
      'switching account without a logout retires the old token first',
      () async {
        final backend = FakeDeviceTokenRemoteDataSource();
        final h = _Harness();
        await h.start(backend: backend);
        await h.signIn();
        final deletesBefore = h.messaging.deleteTokenCount;
        backend.calls.clear();

        await h.signIn(_otherUser);

        expect(h.messaging.deleteTokenCount, deletesBefore + 1);
        expect(backend.calls, hasLength(1));
        expect(backend.calls.single, isNot('register:token-1'));
      },
    );

    test('switching account never deletes the previous user\'s device with '
        'the new user\'s token; each user keeps their own record', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness();
      await h.start(backend: backend);
      await h.signIn();
      await h.signIn(_otherUser);

      expect(backend.calls.where((c) => c.startsWith('unregister:')), isEmpty);
      final store = DeviceRegistrationStore(h.store);
      expect(
        (await store.read(testAuthUserComplete.id))?.deviceId,
        'id-token-1',
      );
      expect((await store.read(_otherUser.id))?.deviceId, 'id-token-2');

      // Logging out the second user deletes only the second user's record.
      await h.session.logout();
      await pumpEventQueue();
      expect(backend.calls.where((c) => c.startsWith('unregister:')), [
        'unregister:id-token-2',
      ]);
      expect(
        (await store.read(testAuthUserComplete.id))?.deviceId,
        'id-token-1',
      );
    });

    test('an expired session keeps the record (no bearer token to delete '
        'it with) and the next sign-in cleans it up', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness();
      await h.start(backend: backend);
      await h.signIn();
      await h.session.expireSession();
      await pumpEventQueue();

      expect(backend.calls, ['register:token-1']);

      await h.signIn();
      expect(backend.calls, [
        'register:token-1',
        'register:token-2',
        'unregister:id-token-1',
      ]);
    });

    test('a quick logout then login runs register/unregister in order, '
        'never interleaved', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness();
      h.authRemote.logoutImpl = () async => backend.calls.add('auth-logout');
      await h.start(backend: backend);
      h.session.setAuthenticated(
        user: testAuthUserComplete,
        isProfileComplete: true,
      );
      final logout = h.session.logout();
      h.session.setAuthenticated(user: _otherUser, isProfileComplete: true);
      await logout;
      await pumpEventQueue();

      expect(backend.calls.first, 'register:token-1');
      expect(backend.calls, contains('unregister:id-token-1'));
      expect(
        backend.calls.indexOf('unregister:id-token-1'),
        lessThan(backend.calls.indexOf('auth-logout')),
      );
    });

    test(
      'a signed-out cold start clears any token left by a previous run',
      () async {
        final h = _Harness();
        await h.start();
        await h.session.restore(); // no stored token -> unauthenticated
        await pumpEventQueue();

        expect(h.messaging.deleteTokenCount, 1);
      },
    );
  });

  group('foreground messages', () {
    const invitation = PushMessage(
      messageId: 'm1',
      title: 'Family invitation',
      body: 'Asha invited you',
      data: {'type': 'family_invitation', 'family_id': '12'},
    );

    test('are displayed locally on the general channel with the payload '
        'attached for tap routing', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();

      h.messaging.emitForeground(invitation);
      await pumpEventQueue();

      final shown = h.local.shown.single;
      expect(shown.channel, AppNotificationChannel.general);
      expect(shown.title, 'Family invitation');
      expect(shown.body, 'Asha invited you');
      expect(
        NotificationPayload.tryDecode(shown.payload)?.type,
        NotificationType.familyInvitation,
      );
    });

    test('safety alerts use the channel the server chose', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();

      const cases = [
        ({'type': 'safety_checkin_ring'}, AppNotificationChannel.checkInRing),
        (
          {'type': 'safety_check_missed', 'alert_level': 'loud'},
          AppNotificationChannel.missedCheckIn,
        ),
        ({'type': 'safety_check_missed'}, AppNotificationChannel.general),
        (
          {'type': 'safety_check_missed', 'alert_level': 'other'},
          AppNotificationChannel.general,
        ),
        // Only a missed check-in can be made loud this way.
        (
          {'type': 'safety_reminder_due', 'alert_level': 'loud'},
          AppNotificationChannel.general,
        ),
      ];
      for (final (index, (data, channel)) in cases.indexed) {
        h.messaging.emitForeground(
          PushMessage(messageId: 'safety-$index', title: 'T', data: data),
        );
        await pumpEventQueue();
        expect(h.local.shown.last.channel, channel, reason: '$data');
      }
      expect(h.local.shown, hasLength(cases.length));
    });

    test('sos_alert uses the SOS channel', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();

      h.messaging.emitForeground(
        const PushMessage(
          messageId: 'm2',
          title: 'SOS',
          data: {'type': 'sos_alert'},
        ),
      );
      await pumpEventQueue();

      expect(h.local.shown.single.channel, AppNotificationChannel.sosAlerts);
    });

    test('sos (the backend\'s type) uses the SOS channel and is listed as an '
        'emergency alert', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();

      h.messaging.emitForeground(
        const PushMessage(
          messageId: 'm-sos',
          title: 'Emergency SOS',
          body: 'A family member needs assistance.',
          data: {
            'type': 'sos',
            'sos_id': '501',
            'family_id': '12',
            'notification_id': '9001',
          },
        ),
      );
      await pumpEventQueue();

      final shown = h.local.shown.single;
      expect(shown.channel, AppNotificationChannel.sosAlerts);
      expect(
        NotificationPayload.tryDecode(shown.payload)?.type,
        NotificationType.sosAlert,
      );
      expect(
        h.container.read(notificationCenterProvider).items.single.category,
        AppNotificationCategory.sosAlert,
      );
    });

    for (final (type, category) in [
      ('sos_resolved', AppNotificationCategory.sosResolved),
      ('sos_acknowledged', AppNotificationCategory.sosAcknowledged),
    ]) {
      test('$type uses the general channel, keeps its ids for the tap and is '
          'listed as an SOS update', () async {
        final h = _Harness();
        await h.start();
        await h.signIn();

        h.messaging.emitForeground(
          PushMessage(
            messageId: 'm-$type',
            title: 'SOS update',
            body: 'Body',
            data: {
              'type': type,
              'sos_id': '501',
              'family_id': '12',
              'notification_id': '9002',
            },
          ),
        );
        await pumpEventQueue();

        final shown = h.local.shown.single;
        expect(shown.channel, AppNotificationChannel.general);
        final payload = NotificationPayload.tryDecode(shown.payload)!;
        expect(payload.rawType, type);
        expect(payload.data['sos_id'], '501');
        expect(payload.data['family_id'], '12');
        expect(
          h.container.read(notificationCenterProvider).items.single.category,
          category,
        );
      });
    }

    test('family_invitation and unknown types still use the general '
        'channel', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();

      h.messaging
        ..emitForeground(
          const PushMessage(
            messageId: 'm-inv',
            title: 'Invite',
            data: {'type': 'family_invitation'},
          ),
        )
        ..emitForeground(
          const PushMessage(
            messageId: 'm-new',
            title: 'New',
            data: {'type': 'join_approved'},
          ),
        );
      await pumpEventQueue();

      expect(
        h.local.shown.map((n) => n.channel),
        everyElement(AppNotificationChannel.general),
      );
      expect(h.local.shown, hasLength(2));
    });

    test('the same message delivered twice is shown once', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();

      h.messaging
        ..emitForeground(invitation)
        ..emitForeground(invitation);
      await pumpEventQueue();

      expect(h.local.shown, hasLength(1));
    });

    test('the same SOS delivered twice is shown (and so sounds) once and '
        'listed once', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();

      const sos = PushMessage(
        messageId: 'm-sos-dup',
        title: 'Emergency SOS',
        data: {'type': 'sos', 'sos_id': '501', 'family_id': '12'},
      );
      h.messaging
        ..emitForeground(sos)
        ..emitForeground(sos);
      await pumpEventQueue();

      expect(h.local.shown, hasLength(1));
      expect(h.local.shown.single.channel, AppNotificationChannel.sosAlerts);
      expect(h.container.read(notificationCenterProvider).items, hasLength(1));
    });

    test('an SOS with missing or malformed ids is still shown on the SOS '
        'channel, without throwing', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();

      h.messaging
        ..emitForeground(
          const PushMessage(
            messageId: 'm-sos-noids',
            title: 'Emergency SOS',
            data: {'type': 'sos'},
          ),
        )
        ..emitForeground(
          const PushMessage(
            messageId: 'm-sos-bad',
            title: 'Emergency SOS',
            data: {'type': 'sos', 'sos_id': 'abc', 'family_id': '-1'},
          ),
        );
      await pumpEventQueue();

      expect(
        h.local.shown.map((n) => n.channel),
        [AppNotificationChannel.sosAlerts, AppNotificationChannel.sosAlerts],
      );
      expect(h.container.read(pushNotificationControllerProvider).error, isNull);
      expect(h.taps.taps, isEmpty, reason: 'showing never navigates');
    });

    test(
      'are not shown locally when the OS already presents them (iOS)',
      () async {
        final h = _Harness()
          ..messaging.osPresentsForegroundNotifications = true;
        await h.start();
        await h.signIn();

        h.messaging.emitForeground(invitation);
        await pumpEventQueue();

        expect(h.local.shown, isEmpty);
      },
    );

    // CHANGED 2026-12-18 (F3, docs/SOS_DELIVERY_INVESTIGATION.md): this used
    // a data-only `sos_alert`, which is now shown on the SOS channel with
    // fixed text (see sos_delivery_fixes_test.dart). The rule still holds
    // for every other type, so it now uses a data-only invitation.
    test('a data-only message (not SOS) displays nothing', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();

      h.messaging.emitForeground(
        const PushMessage(messageId: 'm3', data: {'type': 'family_invitation'}),
      );
      await pumpEventQueue();

      expect(h.local.shown, isEmpty);
    });

    test('are not shown when nobody is signed in', () async {
      final h = _Harness();
      await h.start();

      h.messaging.emitForeground(invitation);
      await pumpEventQueue();

      expect(h.local.shown, isEmpty);
    });

    test('addressed to a different user are not shown', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();

      h.messaging.emitForeground(
        const PushMessage(
          messageId: 'm4',
          title: 'SOS',
          data: {'type': 'sos_alert', 'recipient_user_id': '2'},
        ),
      );
      await pumpEventQueue();

      expect(h.local.shown, isEmpty);
    });
  });

  group('Notification Center', () {
    const invitation = PushMessage(
      messageId: 'm1',
      title: 'Family invitation',
      body: 'Asha invited you',
      data: {'type': 'family_invitation'},
    );

    test(
      'a foreground message is listed once, unread, with its type',
      () async {
        final h = _Harness();
        await h.start();
        await h.signIn();

        h.messaging
          ..emitForeground(invitation)
          ..emitForeground(invitation);
        await pumpEventQueue();

        final item = h.center.items.single;
        expect(item.category, AppNotificationCategory.familyInvitation);
        expect(item.title, 'Family invitation');
        expect(item.message, 'Asha invited you');
        expect(item.isRead, isFalse);
        expect(h.center.unreadCount, 1);
        expect(h.center.source, NotificationHistorySource.deviceSession);
      },
    );

    test('is listed even when the OS presents the notification itself '
        '(iOS)', () async {
      final h = _Harness()..messaging.osPresentsForegroundNotifications = true;
      await h.start();
      await h.signIn();

      h.messaging.emitForeground(invitation);
      await pumpEventQueue();

      expect(h.center.items, hasLength(1));
    });

    test(
      'signed-out, other-user and data-only messages are not listed',
      () async {
        final h = _Harness();
        await h.start();
        h.messaging.emitForeground(invitation);
        await h.signIn();

        h.messaging
          ..emitForeground(
            const PushMessage(
              messageId: 'm4',
              title: 'SOS',
              data: {'type': 'sos_alert', 'recipient_user_id': '2'},
            ),
          )
          ..emitForeground(
            const PushMessage(messageId: 'm3', data: {'type': 'sos_alert'}),
          );
        await pumpEventQueue();

        expect(h.center.items, isEmpty);
      },
    );

    test('logout empties the list', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();
      h.messaging.emitForeground(invitation);
      await pumpEventQueue();

      await h.session.logout();
      await pumpEventQueue();

      expect(h.center.items, isEmpty);
    });

    test('another account never sees the previous account\'s list', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();
      h.messaging.emitForeground(invitation);
      await pumpEventQueue();

      await h.signIn(_otherUser);

      expect(h.center.items, isEmpty);
    });
  });

  group('notification taps', () {
    test('tapping an OS notification while backgrounded is routed', () async {
      final h = _Harness();
      await h.start();

      h.messaging.emitOpened(
        const PushMessage(data: {'type': 'family_invitation'}),
      );

      expect(h.taps.taps.single.type, NotificationType.familyInvitation);
    });

    test('a tap that launched the app from terminated is routed', () async {
      final h = _Harness()
        ..messaging.initialMessage = const PushMessage(
          data: {'type': 'sos_alert'},
        );
      await h.start();

      expect(h.taps.taps.single.type, NotificationType.sosAlert);
    });

    test('a launch from a locally displayed notification is routed', () async {
      final h = _Harness()..local.launchPayload = '{"type":"sos_alert"}';
      await h.start();

      expect(h.taps.taps.single.type, NotificationType.sosAlert);
    });

    test('tapping a locally displayed notification is routed', () async {
      final h = _Harness();
      await h.start();

      h.local.tap('{"type":"family_invitation"}');

      expect(h.taps.taps.single.type, NotificationType.familyInvitation);
    });

    test('a malformed tap payload is ignored', () async {
      final h = _Harness();
      await h.start();

      h.local
        ..tap(null)
        ..tap('not json');

      expect(h.taps.taps, isEmpty);
    });

    test('a normal launch routes nothing', () async {
      final h = _Harness();
      await h.start();

      expect(h.taps.taps, isEmpty);
    });
  });

  group('failure handling (nothing here may crash or block the app)', () {
    test('a permission request that throws does not stop token registration '
        '(the later success clears the error)', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness()
        ..messaging.requestPermissionError = StateError('activity gone');
      await h.start(backend: backend);
      await h.signIn();

      expect(h.state.permission, PushPermissionStatus.notDetermined);
      expect(backend.calls, ['register:token-1']);
      expect(h.state.tokenSync, DeviceTokenSyncStatus.registered);
    });

    test('a denied permission still lists foreground messages in the '
        'Notification Center', () async {
      final h = _Harness()
        ..messaging.permissionResult = PushPermissionStatus.denied;
      await h.start();
      await h.signIn();

      h.messaging.emitForeground(
        const PushMessage(
          messageId: 'd1',
          title: 'Family invitation',
          data: {'type': 'family_invitation'},
        ),
      );
      await pumpEventQueue();

      expect(h.center.items, hasLength(1));
    });

    test('an error on the token-refresh stream is reported, and a later '
        'refresh still registers', () async {
      final backend = FakeDeviceTokenRemoteDataSource();
      final h = _Harness();
      await h.start(backend: backend);
      await h.signIn();

      h.messaging.emitTokenRefreshError(StateError('SERVICE_NOT_AVAILABLE'));
      await pumpEventQueue();
      expect(h.state.error, isNotNull);

      h.messaging.emitTokenRefresh('token-after-error');
      await pumpEventQueue();
      expect(backend.calls, contains('register:token-after-error'));
      expect(h.state.tokenSync, DeviceTokenSyncStatus.registered);
    });

    test('a deleteToken failure on logout is reported and logout still '
        'completes', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();
      h.messaging.deleteTokenError = StateError('offline');

      await h.session.logout();
      await pumpEventQueue();

      expect(h.authRemote.logoutCallCount, 1);
      expect(h.authLocal.token, isNull);
      expect(h.state.error, isNotNull);
    });

    test('an unknown type with notification + data blocks is shown on the '
        'general channel and listed as a general notification', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();

      h.messaging.emitForeground(
        const PushMessage(
          messageId: 'u1',
          title: 'Something new',
          body: 'From a newer backend',
          data: {'type': 'geofence_exit', 'zone': '3'},
        ),
      );
      await pumpEventQueue();

      final shown = h.local.shown.single;
      expect(shown.channel, AppNotificationChannel.general);
      final payload = NotificationPayload.tryDecode(shown.payload)!;
      expect(payload.type, NotificationType.unknown);
      expect(payload.rawType, 'geofence_exit');
      expect(h.center.items.single.category, AppNotificationCategory.general);
    });

    test('a message without a type is still shown, never crashes', () async {
      final h = _Harness();
      await h.start();
      await h.signIn();

      h.messaging.emitForeground(
        const PushMessage(messageId: 'n1', title: 'Hello', data: {}),
      );
      await pumpEventQueue();

      expect(h.local.shown, hasLength(1));
    });
  });
}
