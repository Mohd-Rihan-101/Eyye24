import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_controller.dart';
import 'package:eyye24_app/features/notifications/domain/push_message.dart';
import 'package:eyye24_app/features/notifications/data/notification_history_remote_data_source.dart';
import 'package:eyye24_app/features/notifications/domain/app_notification.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/push_notification_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/push_notification_state.dart';
import 'package:eyye24_app/features/notifications/presentation/screens/notification_center_screen.dart';
import 'package:eyye24_app/features/notifications/presentation/widgets/home_alert_banners.dart';
import 'package:eyye24_app/features/sos/domain/own_active_sos.dart';
import 'package:eyye24_app/features/sos/domain/sos_alert.dart';
import 'package:eyye24_app/features/sos/presentation/providers/own_active_sos_controller.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_live_controllers.dart';
import 'package:eyye24_app/features/sos/presentation/screens/sos_alert_screen.dart';
import 'package:eyye24_app/features/sos/presentation/widgets/own_sos_resume_checker.dart';

import '../../support/container_owner.dart';
import '../../support/demo_test_doubles.dart';
import '../../support/subscription_test_doubles.dart';
import '../auth/test_doubles.dart';
import '../family/family_test_doubles.dart';
import '../notifications/notification_test_doubles.dart';
import 'sos_test_doubles.dart';

// The sender's own active SOS (docs/SOS_SENDER_ACTIVE_ALERT.md): remembered
// per user after a confirmed trigger, re-checked with SOS Details, shown on
// Home and in Notifications until the server says it is over. Fakes only:
// no HTTP (every test asserts the shared API client saw no request).

/// Holds every `fetchDetails` until [open] is called, so the "Checking…"
/// state can be seen.
class _GatedSos extends FakeSosRemoteDataSource {
  Completer<void>? gate = Completer<void>();

  void open() => gate?.complete();

  @override
  Future<SosAlert> fetchDetails({
    required String familyId,
    required String sosId,
  }) async {
    final waiting = gate;
    if (waiting != null) await waiting.future;
    return super.fetchDetails(familyId: familyId, sosId: sosId);
  }
}

class _FixedPush extends PushNotificationController {
  @override
  PushNotificationState build() => const PushNotificationState(
    permission: PushPermissionStatus.granted,
    tokenSync: DeviceTokenSyncStatus.registered,
  );

  @override
  Future<void> refreshDeliveryHealth({bool includePermission = true}) async {}
}

const _otherUser = AuthUser(
  id: 2,
  mobile: '+919800000002',
  name: 'Ravi',
  mobileVerifiedAt: '2026-01-01T00:00:00Z',
  status: 'active',
);

const _ownKey = ValueKey('home-own-sos-banner');
const _receiverKey = ValueKey('home-active-sos-banner');

late FakeFamilyRemoteDataSource families;
late FakeSosRemoteDataSource sos;
late FakeLocalStore store;
late RecordingInterceptor api;
late DateTime _clock;

String _storedJson(List<OwnActiveSos> records) => jsonEncode({
  'alerts': [for (final record in records) record.toJson()],
});

OwnActiveSos _record({
  String sosId = '501',
  String familyId = '10',
  int userId = 1,
  String? circleName = 'The Smiths',
}) => OwnActiveSos(
  sosId: sosId,
  familyId: familyId,
  userId: userId,
  triggeredAt: DateTime.utc(2026, 12, 19, 8),
  circleName: circleName,
);

/// Saves [records] for user 1, as a previous app run would have.
void _seed(List<OwnActiveSos> records, {int userId = 1}) =>
    store.values[OwnActiveSosController.storageKey(userId)] = _storedJson(
      records,
    );

Map<String, dynamic>? _saved({int userId = 1}) {
  final raw = store.values[OwnActiveSosController.storageKey(userId)];
  return raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
}

List<String> _savedIds({int userId = 1}) => [
  for (final item in (_saved(userId: userId)?['alerts'] as List?) ?? [])
    (item as Map)['sos_id'] as String,
];

List<Override> _overrides({
  FakeSosRemoteDataSource? remote,
  List<AppNotification> inbox = const [],
}) => [
  ...familyTestOverrides(families, authenticated: false),
  ...activeSubscriptionOverrides,
  localStoreProvider.overrideWithValue(store),
  recordApiCalls(api),
  ownSosClockProvider.overrideWithValue(() => _clock),
  sosApiEnabledProvider.overrideWithValue(true),
  sosRemoteDataSourceProvider.overrideWithValue(remote ?? sos),
  sosLocationRemoteDataSourceProvider.overrideWithValue(
    FakeSosLocationRemoteDataSource(),
  ),
  notificationHistoryRemoteDataSourceProvider.overrideWithValue(
    FakeNotificationHistoryRemoteDataSource(inbox),
  ),
  pushNotificationControllerProvider.overrideWith(_FixedPush.new),
];

void _signIn(
  ProviderContainer container, [
  AuthUser user = testAuthUserComplete,
]) => container
    .read(authSessionProvider.notifier)
    .setAuthenticated(user: user, isProfileComplete: true);

/// A signed-in container with the own-SOS controller started (and its
/// restore finished).
Future<ProviderContainer> _start({
  FakeSosRemoteDataSource? remote,
  AuthUser user = testAuthUserComplete,
}) async {
  final container = ProviderContainer(overrides: _overrides(remote: remote));
  addTearDown(container.dispose);
  _signIn(container, user);
  container.listen(ownActiveSosProvider, (_, _) {});
  await pumpEventQueue();
  return container;
}

List<OwnActiveSosEntry> _own(ProviderContainer container) =>
    container.read(ownActiveSosProvider);

AppNotification _receiverRecord() => parseServerNotification({
  'id': 40,
  'type': 'sos',
  'title': 'Emergency SOS',
  'body': 'A Safe Circle member needs help',
  'data': {'type': 'sos', 'sos_id': '24', 'family_id': '29'},
  'read_at': null,
  'created_at': '2026-12-17T10:00:00Z',
});

void main() {
  setUp(() {
    families = FakeFamilyRemoteDataSource([
      const FamilyGroup(id: '10', name: 'The Smiths', typeValue: 'home'),
    ]);
    sos = FakeSosRemoteDataSource();
    store = FakeLocalStore();
    api = RecordingInterceptor();
    _clock = DateTime.utc(2026, 12, 19, 9);
  });

  tearDown(() => expect(api.requests, isEmpty));

  group('remembered on trigger', () {
    test('a confirmed trigger is saved for the sender, with the circle name; '
        'no extra status call', () async {
      final container = await _start();
      await container.read(familyProvider.notifier).loadFamilies();
      final sub = container.listen(sosSendProvider, (_, _) {});
      addTearDown(sub.close);

      // CHANGED 2026-12-20 (one-tap SOS): send() became sendToCircles().
      await container.read(sosSendProvider.notifier).sendToCircles([
        const FamilyGroup(id: '10', name: 'The Smiths'),
      ]);
      await pumpEventQueue();

      final own = _own(container);
      expect(own, hasLength(1));
      expect(own.single.check, OwnSosCheck.active);
      expect(own.single.record.key, (familyId: '10', sosId: '501'));
      expect(own.single.record.circleName, 'The Smiths');
      final saved = (_saved()!['alerts'] as List).single as Map;
      expect(saved['sos_id'], '501');
      expect(saved['family_id'], '10');
      expect(saved['user_id'], 1);
      expect(saved['circle_name'], 'The Smiths');
      expect(saved['triggered_at'], '2026-10-20T09:00:00.000Z');
      expect(sos.triggers, hasLength(1));
      expect(sos.detailCalls, isEmpty);
    });

    test('a failed trigger saves nothing', () async {
      sos.triggerImpl = (_) async => throw const NetworkException('offline');
      final container = await _start();
      final sub = container.listen(sosSendProvider, (_, _) {});
      addTearDown(sub.close);

      // CHANGED 2026-12-20 (one-tap SOS): send() became sendToCircles().
      await container.read(sosSendProvider.notifier).sendToCircles([
        const FamilyGroup(id: '10', name: 'The Smiths'),
      ]);
      await pumpEventQueue();

      expect(_own(container), isEmpty);
      expect(store.values, isEmpty);
    });

    test('a newer SOS is shown first; the older one is kept and checked, '
        'never dropped without the server', () async {
      final container = await _start();
      final own = container.read(ownActiveSosProvider.notifier);
      own.remember(sosTestAlert(sosId: '501'), userId: 1);
      await pumpEventQueue();
      expect(sos.detailCalls, isEmpty);

      // Offline while checking the older one: it stays.
      sos.detailsErrorById['501'] = const NetworkException('offline');
      _clock = _clock.add(const Duration(minutes: 5));
      own.remember(sosTestAlert(sosId: '502'), userId: 1);
      await pumpEventQueue();
      expect(sos.detailCalls, ['501']);
      expect([for (final e in _own(container)) e.record.sosId], ['502', '501']);
      expect(_own(container)[0].check, OwnSosCheck.active);
      expect(_own(container)[1].check, OwnSosCheck.couldNotCheck);
      expect(_savedIds(), ['502', '501']);

      // The server says the older one is resolved: only then it goes.
      sos.detailsErrorById.remove('501');
      sos.detailsById['501'] = sosTestAlert(
        sosId: '501',
        status: SosStatus.resolved,
      );
      sos.detailsById['502'] = sosTestAlert(sosId: '502');
      _clock = _clock.add(const Duration(minutes: 5));
      own.remember(sosTestAlert(sosId: '503'), userId: 1);
      await pumpEventQueue();
      expect([for (final e in _own(container)) e.record.sosId], ['503', '502']);
      expect(_savedIds(), ['503', '502']);
    });
  });

  group('per user', () {
    test("another account on this phone never sees it, and user 1's record "
        'stays saved', () async {
      _seed([_record()]);
      // A record for another user inside user 2's key is ignored too.
      _seed([_record(sosId: '900', userId: 1)], userId: 2);
      final container = await _start(user: _otherUser);

      expect(_own(container), isEmpty);
      expect(sos.detailCalls, isEmpty);
      expect(_savedIds(), ['501']);
    });

    test('saved for the account that raised it if the session changed '
        'meanwhile', () async {
      final container = await _start(user: _otherUser);
      container
          .read(ownActiveSosProvider.notifier)
          .remember(sosTestAlert(), userId: 1);
      await pumpEventQueue();

      expect(_own(container), isEmpty);
      expect(_savedIds(), ['501']);
      expect(_saved(userId: 2), isNull);
    });

    test('logout removes it from this device', () async {
      final container = await _start();
      container
          .read(ownActiveSosProvider.notifier)
          .remember(sosTestAlert(), userId: 1);
      await pumpEventQueue();
      expect(_savedIds(), ['501']);

      await container.read(authSessionProvider.notifier).logout();
      await pumpEventQueue();

      expect(
        container.read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
      expect(_own(container), isEmpty);
      expect(_saved(), isNull);

      // Signing in again finds nothing to restore.
      _signIn(container);
      await pumpEventQueue();
      expect(_own(container), isEmpty);
      expect(sos.detailCalls, isEmpty);
    });
  });

  group('cold start and re-checks', () {
    test('restored as "checking", then active from SOS Details', () async {
      _seed([_record()]);
      final gated = _GatedSos();
      final container = await _start(remote: gated);

      expect(_own(container).single.check, OwnSosCheck.checking);
      expect(gated.detailCalls, isEmpty);

      gated.open();
      await pumpEventQueue();
      expect(gated.detailCalls, ['501']);
      expect(gated.alertFamilyIds, ['10']);
      expect(_own(container).single.check, OwnSosCheck.active);
      expect(_own(container).single.record.circleName, 'The Smiths');
    });

    for (final (name, answer) in <(String, Object)>[
      ('resolved', sosTestAlert(status: SosStatus.resolved)),
      ('404', const ServerException('Not found', statusCode: 404)),
      ('403', const UnauthorizedException('Forbidden', statusCode: 403)),
    ]) {
      test('cleared when the server answers $name', () async {
        _seed([_record()]);
        if (answer is SosAlert) {
          sos.details = answer;
        } else {
          sos.detailsError = answer;
        }
        final container = await _start();

        expect(sos.detailCalls, ['501']);
        expect(_own(container), isEmpty);
        expect(_saved(), isNull);
      });
    }

    for (final (name, error) in <(String, Object)>[
      ('offline', const NetworkException('offline')),
      ('a timeout', const RequestTimeoutException('timeout')),
      ('a 500', const ServerException('boom', statusCode: 500)),
    ]) {
      test('kept as "could not check" on $name (never guessed)', () async {
        _seed([_record()]);
        sos.detailsError = error;
        final container = await _start();

        expect(_own(container).single.check, OwnSosCheck.couldNotCheck);
        expect(_savedIds(), ['501']);
      });
    }

    test('401: the session ends, but the record stays saved for this '
        'account', () async {
      _seed([_record()]);
      sos.detailsError = const UnauthorizedException(
        'Expired',
        statusCode: 401,
      );
      final container = await _start();

      expect(
        container.read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
      expect(_savedIds(), ['501']);
    });

    test('a resume re-check is throttled; a forced one asks the server '
        'again', () async {
      _seed([_record()]);
      sos.detailsError = const NetworkException('offline');
      final container = await _start();
      expect(sos.detailCalls, ['501']);

      sos.detailsError = null;
      final own = container.read(ownActiveSosProvider.notifier);
      await own.recheck();
      expect(sos.detailCalls, ['501'], reason: 'checked moments ago');

      await own.recheck(force: true);
      expect(sos.detailCalls, ['501', '501']);
      expect(_own(container).single.check, OwnSosCheck.active);
    });
  });

  group('the SOS alert screen keeps it in step', () {
    test('a resolve clears it', () async {
      final container = await _start();
      container
          .read(ownActiveSosProvider.notifier)
          .remember(sosTestAlert(), userId: 1);
      const key = (familyId: '10', sosId: '501');
      final sub = container.listen(sosAlertProvider(key), (_, _) {});
      addTearDown(sub.close);
      await pumpEventQueue();

      await container.read(sosAlertProvider(key).notifier).resolve();
      await pumpEventQueue();

      expect(sos.resolveCalls, hasLength(1));
      expect(_own(container), isEmpty);
      expect(_saved(), isNull);
    });

    test('loading it as resolved (resolved elsewhere) clears it', () async {
      final container = await _start();
      container
          .read(ownActiveSosProvider.notifier)
          .remember(sosTestAlert(), userId: 1);
      sos.details = sosTestAlert(status: SosStatus.resolved);
      const key = (familyId: '10', sosId: '501');
      final sub = container.listen(sosAlertProvider(key), (_, _) {});
      addTearDown(sub.close);
      await pumpEventQueue();

      expect(_own(container), isEmpty);
    });

    test('a load that fails offline keeps it', () async {
      final container = await _start();
      container
          .read(ownActiveSosProvider.notifier)
          .remember(sosTestAlert(), userId: 1);
      sos.detailsError = const NetworkException('offline');
      const key = (familyId: '10', sosId: '501');
      final sub = container.listen(sosAlertProvider(key), (_, _) {});
      addTearDown(sub.close);
      await pumpEventQueue();

      expect(_savedIds(), ['501']);
      expect(_own(container), hasLength(1));
    });
  });

  group('Home banner', () {
    Future<ProviderContainer> pumpHome(
      WidgetTester tester, {
      FakeSosRemoteDataSource? remote,
      List<AppNotification> inbox = const [],
    }) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: _overrides(remote: remote, inbox: inbox),
      );
      addTearDown(container.dispose);
      _signIn(container);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    OwnSosResumeChecker(child: SizedBox.shrink()),
                    HomeAlertBanners(),
                  ],
                ),
              ),
            ),
          ),
          GoRoute(
            path: RoutePaths.sosAlert,
            builder: (context, state) => SosAlertScreen(
              familyId: state.pathParameters['familyId']!,
              sosId: state.pathParameters['sosId']!,
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ContainerOwner(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('after a trigger, Back lands on Home with the banner; it '
        'reopens the alert; Resolve clears it', (tester) async {
      sos.detailsAfterResolve = sosTestAlert(status: SosStatus.resolved);
      final container = await pumpHome(tester);
      expect(find.byKey(_ownKey), findsNothing);

      // What a confirmed trigger does (the send flow is tested above).
      container
          .read(ownActiveSosProvider.notifier)
          .remember(sosTestAlert(), userId: 1, circleName: 'The Smiths');
      await tester.pumpAndSettle();

      expect(find.byKey(_ownKey), findsOneWidget);
      expect(find.text('Your SOS is active'), findsOneWidget);
      expect(
        find.text(
          'Responses not available yet\n'
          'In The Smiths. Tap to open it and mark yourself safe.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(_ownKey));
      await tester.pumpAndSettle();
      expect(find.text('This SOS is active.'), findsOneWidget);

      // Back without resolving: Home, banner still there.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byKey(_ownKey), findsOneWidget);

      await tester.tap(find.byKey(_ownKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text("I'm Safe — Resolve"));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resolve'));
      await tester.pumpAndSettle();
      expect(find.text('This SOS has been resolved.'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byKey(_ownKey), findsNothing);
      expect(_saved(), isNull);
    });

    testWidgets('cold start: "checking" from the saved record, then '
        'active; it opens the alert', (tester) async {
      _seed([_record()]);
      final gated = _GatedSos();
      await pumpHome(tester, remote: gated);

      expect(find.byKey(_ownKey), findsOneWidget);
      expect(find.text('Your SOS — checking status…'), findsOneWidget);

      gated.open();
      await tester.pumpAndSettle();
      expect(find.text('Your SOS is active'), findsOneWidget);

      await tester.tap(find.byKey(_ownKey));
      await tester.pumpAndSettle();
      expect(find.text('This SOS is active.'), findsOneWidget);
      expect(find.text("I'm Safe — Resolve"), findsOneWidget);
    });

    testWidgets('offline: says it could not check, and still opens the '
        'alert', (tester) async {
      _seed([_record()]);
      sos.detailsError = const NetworkException('offline');
      await pumpHome(tester);

      expect(find.text('Your SOS — could not check status'), findsOneWidget);
      await tester.tap(find.byKey(_ownKey));
      await tester.pumpAndSettle();
      expect(find.byType(SosAlertScreen), findsOneWidget);
    });

    testWidgets('on app resume the server is asked again; resolved '
        'elsewhere clears the banner', (tester) async {
      final container = await pumpHome(tester);
      container
          .read(ownActiveSosProvider.notifier)
          .remember(sosTestAlert(), userId: 1);
      await tester.pumpAndSettle();
      expect(find.byKey(_ownKey), findsOneWidget);
      expect(sos.detailCalls, isEmpty);

      void resume() {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      }

      // Moments after the trigger confirmed it: no extra call.
      resume();
      await tester.pumpAndSettle();
      expect(sos.detailCalls, isEmpty);

      sos.details = sosTestAlert(status: SosStatus.resolved);
      _clock = _clock.add(const Duration(minutes: 1));
      resume();
      await tester.pumpAndSettle();

      expect(sos.detailCalls, ['501']);
      expect(find.byKey(_ownKey), findsNothing);
      expect(_saved(), isNull);
    });

    testWidgets("both banners: the sender's own first, then the receiver's", (
      tester,
    ) async {
      _seed([_record()]);
      sos.detailsById['24'] = sosTestAlert(
        sosId: '24',
        familyId: '29',
        triggeredBy: '7',
      );
      await pumpHome(tester, inbox: [_receiverRecord()]);

      expect(find.byKey(_ownKey), findsOneWidget);
      expect(find.byKey(_receiverKey), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(_ownKey)).dy,
        lessThan(tester.getTopLeft(find.byKey(_receiverKey)).dy),
      );
    });

    testWidgets('several open: the newest is opened, and the count is '
        'said', (tester) async {
      _seed([_record(sosId: '502'), _record(sosId: '501')]);
      await pumpHome(tester);

      expect(
        find.textContaining('You have 2 SOS alerts that may still be open.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(_ownKey));
      await tester.pumpAndSettle();
      final screen = tester.widget<SosAlertScreen>(find.byType(SosAlertScreen));
      expect(screen.sosId, '502');
    });
  });

  group('Notifications', () {
    testWidgets('lists "You raised an SOS in <circle>" first; tapping it '
        'opens the alert', (tester) async {
      _seed([_record()]);
      final container = ProviderContainer(overrides: _overrides());
      addTearDown(container.dispose);
      _signIn(container);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const NotificationCenterScreen(),
          ),
          GoRoute(
            path: RoutePaths.sosAlert,
            builder: (context, state) => Text(
              'ALERT ${state.pathParameters['familyId']}/'
              '${state.pathParameters['sosId']}',
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ContainerOwner(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('notification-section-own-sos')),
        findsOneWidget,
      );
      expect(find.text('You raised an SOS in The Smiths'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('own-sos-501')));
      await tester.pumpAndSettle();
      expect(find.text('ALERT 10/501'), findsOneWidget);
    });

    testWidgets('nothing of my own: no section', (tester) async {
      final container = ProviderContainer(overrides: _overrides());
      addTearDown(container.dispose);
      _signIn(container);
      await tester.pumpWidget(
        ContainerOwner(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const NotificationCenterScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('notification-section-own-sos')),
        findsNothing,
      );
    });
  });
}
