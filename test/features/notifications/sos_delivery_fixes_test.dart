import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/location/domain/location_access.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_providers.dart';
import 'package:eyye24_app/features/notifications/data/device_registration_store.dart';
import 'package:eyye24_app/features/notifications/data/local_notification_presenter.dart';
import 'package:eyye24_app/features/notifications/data/notification_history_remote_data_source.dart';
import 'package:eyye24_app/features/notifications/data/sos_push_fallback.dart';
import 'package:eyye24_app/features/notifications/domain/app_notification.dart';
import 'package:eyye24_app/features/notifications/domain/push_message.dart';
import 'package:eyye24_app/features/notifications/presentation/notification_tap_router.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/inbox_sos_status_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/push_notification_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/push_notification_state.dart';
import 'package:eyye24_app/features/notifications/presentation/widgets/home_alert_banners.dart';
import 'package:eyye24_app/features/settings/presentation/screens/notification_settings_screen.dart';
import 'package:eyye24_app/features/sos/data/sos_location_reader.dart';
import 'package:eyye24_app/features/sos/domain/sos_alert.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_live_controllers.dart';
import 'package:eyye24_app/features/sos/presentation/screens/sos_live_screen.dart';

import '../../support/demo_test_doubles.dart' show FakeLocalStore;
import '../../support/subscription_test_doubles.dart';
import '../auth/test_doubles.dart';
import '../family/family_test_doubles.dart';
import '../location/location_test_doubles.dart';
import '../sos/sos_test_doubles.dart';
import 'notification_test_doubles.dart';

// F1-F6 and the Home banners (docs/SOS_DELIVERY_INVESTIGATION.md §4, §8).
// Fakes only: nothing here calls a server, FCM or the OS.

final _registeredAt = DateTime.utc(2026, 12, 18, 9, 30);

/// Push setup with fakes, started like `main()` does.
class _Push {
  final messaging = FakePushMessagingClient();
  final local = FakeLocalNotificationPresenter();
  final taps = RecordingTapRouter();
  final backend = FakeDeviceTokenRemoteDataSource();
  final store = FakeLocalStore();
  late ProviderContainer container;

  Future<void> start() async {
    container = ProviderContainer(
      overrides: [
        authRemoteDataSourceProvider.overrideWithValue(
          FakeAuthRemoteDataSource(),
        ),
        authLocalStorageProvider.overrideWithValue(FakeAuthLocalStorage()),
        localStoreProvider.overrideWithValue(store),
        pushMessagingClientProvider.overrideWithValue(messaging),
        localNotificationPresenterProvider.overrideWithValue(local),
        deviceTokenRemoteDataSourceProvider.overrideWithValue(backend),
        notificationTapRouterProvider.overrideWithValue(taps),
        pushClockProvider.overrideWithValue(() => _registeredAt),
      ],
    );
    addTearDown(container.dispose);
    await container.read(pushNotificationControllerProvider.notifier).start();
    await pumpEventQueue();
  }

  PushNotificationController get controller =>
      container.read(pushNotificationControllerProvider.notifier);
  PushNotificationState get state =>
      container.read(pushNotificationControllerProvider);
  AuthSessionController get session =>
      container.read(authSessionProvider.notifier);

  Future<void> signIn() async {
    session.setAuthenticated(
      user: testAuthUserComplete,
      isProfileComplete: true,
    );
    await pumpEventQueue();
  }
}

PushMessage _dataOnlySos({String id = 'd1', String? recipient}) => PushMessage(
  messageId: id,
  data: {
    'type': 'sos',
    'sos_id': '24',
    'family_id': '29',
    // A data value is never used as display text.
    'title': 'NOT SHOWN',
    'recipient_user_id': ?recipient,
  },
);

AppNotification _sosRecord({int id = 40, String sosId = '24'}) =>
    parseServerNotification({
      'id': id,
      'type': 'sos',
      'title': 'Emergency SOS',
      'body': 'A Safe Circle member needs help',
      'data': {'type': 'sos', 'sos_id': sosId, 'family_id': '29'},
      'read_at': null,
      'created_at': '2026-12-17T10:00:00Z',
    });

DeviceFix _fix({Duration age = const Duration(seconds: 5), DateTime? now}) =>
    DeviceFix(
      latitude: 28.5,
      longitude: 77.2,
      accuracy: 10,
      timestamp: (now ?? DateTime.utc(2026, 12, 18, 12)).subtract(age),
      isMocked: false,
    );

void main() {
  group('F1 Register again + last registration time', () {
    test('records when the server accepted the token, on this phone only '
        '(never the token in state)', () async {
      final p = _Push();
      await p.start();
      await p.signIn();

      expect(p.backend.calls, ['register:token-1']);
      expect(p.state.lastRegisteredAt, _registeredAt);
      expect(p.state.hasToken, isTrue);
      final stored = await DeviceRegistrationStore(
        p.store,
      ).read(testAuthUserComplete.id);
      expect(stored?.registeredAt, _registeredAt);
    });

    test('Register again sends POST /devices/register once even though '
        'the token is already registered', () async {
      final p = _Push();
      await p.start();
      await p.signIn();
      p.backend.deviceIdFor = (_) => 'id-token-1'; // server upserts

      await p.controller.registerAgain();
      expect(p.backend.calls, ['register:token-1', 'register:token-1']);
      expect(p.state.tokenSync, DeviceTokenSyncStatus.registered);
      expect(p.state.isRegistering, isFalse);
    });

    test('if the server makes a new record, the old one is deleted (no '
        'duplicate pushes)', () async {
      final p = _Push();
      await p.start();
      await p.signIn();
      p.backend.deviceIdFor = (_) => 'id-new';

      await p.controller.registerAgain();
      expect(p.backend.calls, [
        'register:token-1',
        'register:token-1',
        'unregister:id-token-1',
      ]);
    });

    test('nothing is sent while signed out', () async {
      final p = _Push();
      await p.start();
      await p.controller.registerAgain();
      expect(p.backend.calls, isEmpty);
    });

    test('an older stored record without a time still reads', () async {
      final store = FakeLocalStore()
        ..values['eyye24_push_device_1'] = jsonEncode({
          'device_id': '15',
          'token': 'a',
        });
      final record = await DeviceRegistrationStore(store).read(1);
      expect(record?.deviceId, '15');
      expect(record?.registeredAt, isNull);
    });
  });

  group('F2/F6 delivery health', () {
    test('reads permission, the app switch, the SOS channel and whether a '
        'token exists, without prompting', () async {
      final p = _Push();
      await p.start();
      await p.signIn();
      final prompts = p.messaging.requestPermissionCount;
      p.messaging.currentPermissionResult = PushPermissionStatus.denied;
      p.local.delivery = (
        appEnabled: false,
        sosChannel: SosChannelCheck.blocked,
      );

      await p.controller.refreshDeliveryHealth();
      expect(p.messaging.requestPermissionCount, prompts, reason: 'no prompt');
      expect(p.state.permission, PushPermissionStatus.denied);
      expect(p.state.appNotificationsEnabled, isFalse);
      expect(p.state.sosChannel, SosChannelCheck.blocked);
      expect(p.state.hasToken, isTrue);
      expect(p.state.hasDeliveryProblem, isTrue);
    });

    test('each problem on its own counts', () {
      const ok = PushNotificationState(
        permission: PushPermissionStatus.granted,
        tokenSync: DeviceTokenSyncStatus.registered,
        appNotificationsEnabled: true,
        sosChannel: SosChannelCheck.ok,
      );
      expect(ok.hasDeliveryProblem, isFalse);
      expect(
        ok.copyWith(permission: PushPermissionStatus.denied).hasDeliveryProblem,
        isTrue,
      );
      expect(
        ok.copyWith(appNotificationsEnabled: false).hasDeliveryProblem,
        isTrue,
      );
      expect(
        ok.copyWith(sosChannel: SosChannelCheck.blocked).hasDeliveryProblem,
        isTrue,
      );
      expect(
        ok.copyWith(tokenSync: DeviceTokenSyncStatus.failed).hasDeliveryProblem,
        isTrue,
      );
    });

    test('does nothing while signed out', () async {
      final p = _Push();
      await p.start();
      p.local.delivery = (appEnabled: false, sosChannel: SosChannelCheck.ok);
      await p.controller.refreshDeliveryHealth();
      expect(p.state.appNotificationsEnabled, isNull);
    });

    test(
      'the test SOS notification is local only, on the SOS channel',
      () async {
        final p = _Push();
        await p.start();
        await p.signIn();
        final calls = [...p.backend.calls];

        await p.controller.showTestSosNotification();
        final shown = p.local.shown.single;
        expect(shown.channel, AppNotificationChannel.sosAlerts);
        expect(shown.body, contains('Nobody was alerted'));
        expect(p.backend.calls, calls, reason: 'no server call');
      },
    );
  });

  group('F3 data-only SOS', () {
    test('foreground: shown on the SOS channel with fixed text; the tap '
        'payload keeps the ids', () async {
      final p = _Push();
      await p.start();
      await p.signIn();

      p.messaging.emitForeground(_dataOnlySos());
      await pumpEventQueue();

      final shown = p.local.shown.single;
      expect(shown.channel, AppNotificationChannel.sosAlerts);
      expect(shown.title, sosFallbackTitle);
      expect(shown.body, sosFallbackBody);
      final payload = jsonDecode(shown.payload) as Map;
      expect(payload['sos_id'], '24');
      expect(payload['family_id'], '29');
    });

    test(
      'foreground: still dropped for another account, and shown once',
      () async {
        final p = _Push();
        await p.start();
        await p.signIn();

        p.messaging
          ..emitForeground(_dataOnlySos(id: 'x', recipient: '2'))
          ..emitForeground(_dataOnlySos(id: 'y'))
          ..emitForeground(_dataOnlySos(id: 'y'));
        await pumpEventQueue();
        expect(p.local.shown, hasLength(1));
      },
    );

    test('the shared helper (also used in the background) ignores '
        'messages Android already shows and other data-only types', () async {
      final local = FakeLocalNotificationPresenter();
      expect(
        await showDataOnlySosFallback(
          const PushMessage(title: 'SOS', data: {'type': 'sos'}),
          local,
        ),
        isFalse,
      );
      expect(
        await showDataOnlySosFallback(
          const PushMessage(data: {'type': 'family_invitation'}),
          local,
        ),
        isFalse,
      );
      expect(
        await showDataOnlySosFallback(
          const PushMessage(
            data: {'type': 'sos_resolved', 'sos_id': '24', 'family_id': '29'},
          ),
          local,
        ),
        isFalse,
      );
      expect(await showDataOnlySosFallback(_dataOnlySos(), local), isTrue);
      expect(local.shown, hasLength(1));
    });

    test('a data-only sos_acknowledged is shown on the general channel, never '
        'as an emergency', () async {
      final local = FakeLocalNotificationPresenter();
      expect(
        await showDataOnlySosFallback(
          const PushMessage(
            data: {
              'type': 'sos_acknowledged',
              'sos_id': '24',
              'family_id': '29',
            },
          ),
          local,
        ),
        isTrue,
      );
      expect(local.shown.single.channel, AppNotificationChannel.general);
      expect(local.shown.single.title, sosAcknowledgedFallbackTitle);
      expect(local.shown.single.body, sosAcknowledgedFallbackBody);
    });
  });

  group('F4 SOS during session restore', () {
    test('an SOS that arrives before the user is known is shown once the '
        'session is restored', () async {
      final p = _Push();
      await p.start();
      expect(
        p.container.read(authSessionProvider).status,
        isNot(AuthSessionStatus.unauthenticated),
      );

      p.messaging.emitForeground(
        const PushMessage(
          messageId: 'early',
          title: 'Emergency SOS',
          data: {'type': 'sos', 'sos_id': '24', 'family_id': '29'},
        ),
      );
      await pumpEventQueue();
      expect(p.local.shown, isEmpty);

      await p.signIn();
      expect(p.local.shown.single.channel, AppNotificationChannel.sosAlerts);
    });

    test(
      'a held SOS for another account is still dropped after restore',
      () async {
        final p = _Push();
        await p.start();
        p.messaging.emitForeground(_dataOnlySos(id: 'e', recipient: '2'));
        await p.signIn();
        expect(p.local.shown, isEmpty);
      },
    );

    test('a held SOS is dropped if the session ends signed out', () async {
      final p = _Push();
      await p.start();
      p.messaging.emitForeground(_dataOnlySos(id: 'e'));
      await p.session.expireSession();
      await pumpEventQueue();
      await p.signIn();
      expect(p.local.shown, isEmpty);
    });
  });

  group('F5 location', () {
    final now = DateTime.utc(2026, 12, 18, 12);

    test('keeps looking (one request at a time, at most 4) until a usable '
        'fix arrives', () async {
      final service = FakeDeviceLocationService(); // no fix
      final attempt = SosLocationReader(service, () => now, false).start();
      await pumpEventQueue();
      expect(
        service.currentPositionCalls,
        hasLength(SosLocationReader.maxCurrentPositionRequests),
      );
      expect(attempt.isRunning, isFalse);
      expect(attempt.take(), isNull);
      expect(attempt.missingReason, SosLocationMissingReason.noFix);
    });

    test('a fix that was fresh when it arrived but is too old at send time '
        'is not sent', () async {
      var clock = now;
      final service = FakeDeviceLocationService()..current = _fix(now: now);
      final attempt = SosLocationReader(service, () => clock, false).start();
      await pumpEventQueue();
      expect(attempt.hasUsableFix, isTrue);
      clock = now.add(const Duration(minutes: 3));
      expect(attempt.take(), isNull);
    });

    test(
      'the reason for a missing location comes from the access seen',
      () async {
        for (final (status, reason) in [
          (LocationAccessStatus.denied, SosLocationMissingReason.permissionOff),
          (
            LocationAccessStatus.deniedForever,
            SosLocationMissingReason.permissionOff,
          ),
          (
            LocationAccessStatus.serviceDisabled,
            SosLocationMissingReason.serviceOff,
          ),
        ]) {
          final service = FakeDeviceLocationService(
            access: LocationAccess(status),
          );
          final attempt = SosLocationReader(service, () => now, false).start();
          await pumpEventQueue();
          expect(attempt.take(), isNull);
          expect(attempt.missingReason, reason, reason: '$status');
          expect(service.currentPositionCalls, isEmpty);
        }
      },
    );

    testWidgets('the search starts when the SOS screen opens, and the '
        'countdown keeps that search instead of restarting it', (tester) async {
      final service = FakeDeviceLocationService()
        ..currentCompleter = Completer<DeviceFix?>();
      final sos = FakeSosRemoteDataSource();
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...familyTestOverrides(
              FakeFamilyRemoteDataSource([
                const FamilyGroup(id: '29', name: 'my family'),
              ]),
            ),
            localStoreProvider.overrideWithValue(FakeLocalStore()),
            sosApiEnabledProvider.overrideWithValue(true),
            sosRemoteDataSourceProvider.overrideWithValue(sos),
            deviceLocationServiceProvider.overrideWithValue(service),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: GoRouter(
              initialLocation: RoutePaths.sos,
              routes: [
                GoRoute(
                  path: RoutePaths.sos,
                  builder: (context, state) => const SosRouteScreen(),
                ),
              ],
            ),
          ),
        ),
      );
      // CHANGED 2026-12-20 (one-tap SOS): there is no Review / Send SOS
      // Alert step any more; the countdown starts as the screen opens.
      await tester.pumpAndSettle();
      expect(service.currentPositionCalls, hasLength(1), reason: 'warm-up');
      expect(find.byKey(const ValueKey('sos-countdown')), findsOneWidget);

      service.currentCompleter!.complete(_fix(now: DateTime.now().toUtc()));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(service.currentPositionCalls, hasLength(1), reason: 'kept');
      expect(sos.triggerLocations.single, isNotNull);
      expect(find.text('Location included'), findsOneWidget);
    });

    test('the sent result says WHY there is no location', () async {
      final sos = FakeSosRemoteDataSource();
      final container = ProviderContainer(
        overrides: [
          sosApiEnabledProvider.overrideWithValue(true),
          sosRemoteDataSourceProvider.overrideWithValue(sos),
          deviceLocationServiceProvider.overrideWithValue(
            FakeDeviceLocationService(
              access: const LocationAccess(
                LocationAccessStatus.serviceDisabled,
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(sosSendProvider, (_, _) {});
      container.read(sosSendProvider.notifier).prepareLocation();
      await pumpEventQueue();
      // CHANGED 2026-12-20 (one-tap SOS): send() became sendToCircles(),
      // which returns one result per circle.
      final sent = await container.read(sosSendProvider.notifier).sendToCircles(
        [const FamilyGroup(id: '10', name: 'my family')],
      );
      final result = sent?.results.single.result;
      expect(result?.locationIncluded, isFalse);
      expect(
        result?.locationMissingReason,
        SosLocationMissingReason.serviceOff,
      );
    });
  });

  group('Home banners', () {
    Future<
      ({
        ProviderContainer container,
        GoRouter router,
        FakeNotificationHistoryRemoteDataSource history,
      })
    >
    pumpHome(
      WidgetTester tester, {
      required List<AppNotification> inbox,
      required FakeSosRemoteDataSource sos,
      PushNotificationState push = const PushNotificationState(
        permission: PushPermissionStatus.granted,
        tokenSync: DeviceTokenSyncStatus.registered,
      ),
    }) async {
      final history = FakeNotificationHistoryRemoteDataSource(inbox);
      final container = ProviderContainer(
        overrides: [
          ...activeSubscriptionOverrides,
          authLocalStorageProvider.overrideWithValue(FakeAuthLocalStorage()),
          notificationHistoryRemoteDataSourceProvider.overrideWithValue(
            history,
          ),
          sosApiEnabledProvider.overrideWithValue(true),
          sosRemoteDataSourceProvider.overrideWithValue(sos),
          pushNotificationControllerProvider.overrideWith(
            () => _FixedPush(push),
          ),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(authSessionProvider.notifier)
          .setAuthenticated(
            user: testAuthUserComplete,
            isProfileComplete: true,
          );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const Scaffold(
              body: SingleChildScrollView(child: HomeAlertBanners()),
            ),
          ),
          GoRoute(
            path: RoutePaths.sosAlert,
            builder: (context, state) => Text(
              'ALERT ${state.pathParameters['familyId']}/'
              '${state.pathParameters['sosId']}',
            ),
          ),
          GoRoute(
            path: RoutePaths.settingsNotifications,
            builder: (context, state) => const Text('NOTIFICATION SETTINGS'),
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      return (container: container, router: router, history: history);
    }

    testWidgets('an active SOS (confirmed by the server) shows the banner; '
        'tap marks it read and opens that alert', (tester) async {
      final sos = FakeSosRemoteDataSource()
        ..detailsById['24'] = sosTestAlert(sosId: '24', familyId: '29');
      final home = await pumpHome(tester, inbox: [_sosRecord()], sos: sos);

      expect(find.byKey(const ValueKey('home-active-sos-banner')), findsOne);
      expect(find.text('Active emergency alert'), findsOneWidget);
      expect(sos.acknowledgeCalls, isEmpty);

      await tester.tap(find.byKey(const ValueKey('home-active-sos-banner')));
      await tester.pumpAndSettle();
      expect(find.text('ALERT 29/24'), findsOneWidget);
      expect(home.history.calls, ['read:40']);
      expect(sos.acknowledgeCalls, isEmpty);
    });

    testWidgets('a resolved SOS shows no banner', (tester) async {
      final sos = FakeSosRemoteDataSource()
        ..detailsById['24'] = sosTestAlert(
          sosId: '24',
          familyId: '29',
          status: SosStatus.resolved,
        );
      await pumpHome(tester, inbox: [_sosRecord()], sos: sos);
      expect(
        find.byKey(const ValueKey('home-active-sos-banner')),
        findsNothing,
      );
    });

    testWidgets('the banner disappears once the server reports the alert '
        'resolved', (tester) async {
      final sos = FakeSosRemoteDataSource()
        ..detailsById['24'] = sosTestAlert(sosId: '24', familyId: '29');
      final home = await pumpHome(tester, inbox: [_sosRecord()], sos: sos);
      expect(find.byKey(const ValueKey('home-active-sos-banner')), findsOne);

      sos.detailsById['24'] = sosTestAlert(
        sosId: '24',
        familyId: '29',
        status: SosStatus.resolved,
      );
      home.container.read(inboxSosStatusProvider.notifier).recheck();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('home-active-sos-banner')),
        findsNothing,
      );
    });

    testWidgets('an unchecked or unavailable SOS shows no banner', (
      tester,
    ) async {
      final sos = FakeSosRemoteDataSource()
        ..detailsErrorById['24'] = Exception('offline');
      await pumpHome(tester, inbox: [_sosRecord()], sos: sos);
      expect(
        find.byKey(const ValueKey('home-active-sos-banner')),
        findsNothing,
      );
    });

    testWidgets('notifications off: a warning banner that opens '
        'Notification settings', (tester) async {
      await pumpHome(
        tester,
        inbox: const [],
        sos: FakeSosRemoteDataSource(),
        push: const PushNotificationState(
          permission: PushPermissionStatus.denied,
        ),
      );
      expect(
        find.byKey(const ValueKey('home-notifications-off-banner')),
        findsOne,
      );
      expect(find.textContaining('Notifications are off'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('home-notifications-off-banner')),
      );
      await tester.pumpAndSettle();
      expect(find.text('NOTIFICATION SETTINGS'), findsOneWidget);
    });

    testWidgets('nothing to show: no banner at all', (tester) async {
      await pumpHome(tester, inbox: const [], sos: FakeSosRemoteDataSource());
      expect(find.byType(HomeAlertBanners), findsOneWidget);
      expect(
        find.byKey(const ValueKey('home-active-sos-banner')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('home-notifications-off-banner')),
        findsNothing,
      );
    });
  });

  group('Settings › Notifications status (F6)', () {
    testWidgets('shows the checks (never the token) and Register again / '
        'test notification run on tap only', (tester) async {
      final push = _FixedPush(
        PushNotificationState(
          permission: PushPermissionStatus.granted,
          tokenSync: DeviceTokenSyncStatus.registered,
          appNotificationsEnabled: true,
          sosChannel: SosChannelCheck.blocked,
          hasToken: true,
          lastRegisteredAt: DateTime.now().toUtc(),
        ),
      );
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStoreProvider.overrideWithValue(FakeLocalStore()),
            pushNotificationControllerProvider.overrideWith(() => push),
            deviceLocationServiceProvider.overrideWithValue(
              FakeDeviceLocationService(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const NotificationSettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(push.healthRefreshes, 1, reason: 're-read on open');
      expect(find.text('Turned off in phone settings'), findsOneWidget);
      expect(find.text('Present on this phone'), findsOneWidget);
      expect(find.text('Open app settings'), findsOneWidget);
      expect(push.registerAgainCount, 0);
      expect(push.testShown, 0);

      await tester.tap(find.text('Register again'));
      await tester.pump();
      expect(push.registerAgainCount, 1);

      await tester.tap(find.text('Show a test SOS notification'));
      await tester.pump();
      expect(push.testShown, 1);
      expect(find.textContaining('Nobody was alerted'), findsOneWidget);
    });
  });
}

/// A push controller with a fixed state that records the actions.
class _FixedPush extends PushNotificationController {
  _FixedPush(this._initial);

  final PushNotificationState _initial;
  int healthRefreshes = 0;
  int registerAgainCount = 0;
  int testShown = 0;

  @override
  PushNotificationState build() => _initial;

  @override
  Future<void> refreshDeliveryHealth({bool includePermission = true}) async =>
      healthRefreshes++;

  @override
  Future<void> registerAgain() async => registerAgainCount++;

  @override
  Future<void> showTestSosNotification() async => testShown++;
}
