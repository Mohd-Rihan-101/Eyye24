import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/core/utils/maps_launcher.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_providers.dart';
import 'package:eyye24_app/features/sos/domain/sos_alert.dart';
import 'package:eyye24_app/features/sos/domain/sos_live_location.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';
import 'package:eyye24_app/features/sos/presentation/screens/sos_alert_screen.dart';
import 'package:eyye24_app/features/sos/presentation/widgets/sos_live_location_section.dart';

import '../../support/demo_test_doubles.dart';
import '../family/family_test_doubles.dart';
import 'sos_test_doubles.dart';

// The live map on the SOS alert screen, seen by another member. Fakes only:
// every test asserts that no HTTP request was made. Made-up places.

late FakeSosRemoteDataSource sos;
late FakeSosLocationRemoteDataSource remote;
late RecordingInterceptor api;
late DateTime now;
late List<Uri> maps;
late bool mapOpens;

const _forbidden = UnauthorizedException('Forbidden', statusCode: 403);
const _noLive = 'No live location received yet';
const _accessLost = 'This SOS alert is no longer available to you.';

SosAlert _alert({
  SosStatus status = SosStatus.active,
  String triggeredBy = '11',
  bool located = true,
}) => SosAlert(
  sosId: '501',
  familyId: '10',
  triggeredBy: triggeredBy,
  status: status,
  message: 'Need help',
  latitude: located ? 28.4 : null,
  longitude: located ? 77.1 : null,
  triggeredAt: DateTime.utc(2026, 12, 24, 9),
  resolvedAt: status == SosStatus.resolved
      ? DateTime.utc(2026, 12, 24, 10)
      : null,
);

SosLocationPoint _point(double latitude, Duration age) => SosLocationPoint(
  latitude: latitude,
  longitude: 77.2,
  accuracy: 12,
  recordedAt: now.subtract(age),
);

Future<GoRouter> _open(
  WidgetTester tester, {
  bool settle = true,
  Size size = const Size(800, 2000),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const Scaffold(body: Text('START')),
      ),
      GoRoute(
        path: '/other',
        builder: (context, state) => const Scaffold(body: Text('OTHER')),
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
    ProviderScope(
      overrides: [
        ...familyTestOverrides(
          FakeFamilyRemoteDataSource([
            const FamilyGroup(id: '10', name: 'Test Circle'),
          ]),
        ),
        localStoreProvider.overrideWithValue(FakeLocalStore()),
        recordApiCalls(api),
        sosApiEnabledProvider.overrideWithValue(true),
        sosRemoteDataSourceProvider.overrideWithValue(sos),
        sosLocationRemoteDataSourceProvider.overrideWithValue(remote),
        mapsApiKeyConfiguredProvider.overrideWith((ref) async => false),
        locationClockProvider.overrideWithValue(() => now),
        mapsLauncherProvider.overrideWithValue((uri) async {
          maps.add(uri);
          return mapOpens;
        }),
      ],
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    ),
  );
  unawaited(router.push(RoutePaths.sosAlertFor('10', '501')));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }
  return router;
}

/// The next automatic refresh.
Future<void> _poll(WidgetTester tester) async {
  await tester.pump(sosLocationRefreshInterval);
  await tester.pumpAndSettle();
}

Future<void> _lifecycle(
  WidgetTester tester,
  List<AppLifecycleState> states,
) async {
  for (final state in states) {
    tester.binding.handleAppLifecycleStateChanged(state);
    await tester.pump();
  }
}

void main() {
  setUp(() {
    now = DateTime.utc(2026, 12, 24, 10);
    sos = FakeSosRemoteDataSource()..details = _alert();
    remote = FakeSosLocationRemoteDataSource();
    api = RecordingInterceptor();
    maps = [];
    mapOpens = true;
  });

  tearDown(() => expect(api.requests, isEmpty));

  testWidgets('nothing received: says so and shows the starting point', (
    tester,
  ) async {
    await _open(tester);
    expect(find.textContaining(_noLive), findsOneWidget);
    expect(find.text('Where the SOS started'), findsOneWidget);
    expect(find.byKey(const ValueKey('sos-map-start')), findsOneWidget);
    expect(find.text('Live location'), findsNothing);
    expect(find.textContaining('Last updated'), findsNothing);
    expect(remote.trailPages, isEmpty, reason: 'nothing to fetch');
  });

  testWidgets('nothing received and no starting point: no map', (tester) async {
    sos.details = _alert(located: false);
    await _open(tester);
    expect(
      find.text(
        'No live location received yet, and no location was shared when the '
        'SOS started.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('sos-map-start')), findsNothing);
    expect(find.text('Directions'), findsNothing);
  });

  testWidgets('loading, then the live position with its age', (tester) async {
    remote
      ..gate = Completer<void>()
      ..points = [_point(28.5, const Duration(minutes: 1))];
    await _open(tester, settle: false);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.textContaining(_noLive), findsNothing);

    remote.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Live location'), findsOneWidget);
    expect(
      find.text('Last updated 1 min ago · Accuracy ±12 m'),
      findsOneWidget,
    );
    expect(find.text('28.50000, 77.20000'), findsOneWidget);
    expect(find.textContaining('may be outdated'), findsNothing);
  });

  testWidgets('the first live position replaces the starting point', (
    tester,
  ) async {
    await _open(tester);
    remote.points = [_point(28.5, Duration.zero)];
    await _poll(tester);
    expect(find.byKey(const ValueKey('sos-map-live')), findsOneWidget);
    expect(find.byKey(const ValueKey('sos-map-start')), findsNothing);
    expect(find.textContaining(_noLive), findsNothing);
  });

  testWidgets('the trail is fetched only when there is a newer position', (
    tester,
  ) async {
    remote.points = [_point(28.5, Duration.zero)];
    await _open(tester);
    expect(remote.trailPages, [1]);
    await _poll(tester);
    expect(remote.statusCalls, 2);
    expect(remote.trailPages, [1]);

    now = now.add(const Duration(seconds: 20));
    remote.points = [...remote.points, _point(28.6, Duration.zero)];
    await _poll(tester);
    expect(remote.trailPages, [1, 1]);
    expect(find.text('28.60000, 77.20000'), findsOneWidget);
  });

  testWidgets('a long trail: the last page, also after it grows', (
    tester,
  ) async {
    remote
      ..perPage = 2
      ..points = [
        for (var i = 0; i < 5; i++)
          _point(28.1 + i / 10, Duration(minutes: 9 - i)),
      ];
    await _open(tester);
    expect(remote.trailPages, [1, 3]);
    expect(find.text('28.50000, 77.20000'), findsOneWidget);

    remote.points = [
      ...remote.points,
      _point(28.7, const Duration(minutes: 2)),
      _point(28.8, const Duration(minutes: 1)),
    ];
    await _poll(tester);
    expect(remote.trailPages, [1, 3, 3, 4]);
    expect(find.text('28.80000, 77.20000'), findsOneWidget);
  });

  testWidgets('stale: may be outdated, still shown', (tester) async {
    remote
      ..isStale = true
      ..points = [_point(28.5, const Duration(minutes: 7))];
    await _open(tester);
    expect(find.text('This location may be outdated.'), findsOneWidget);
    expect(find.textContaining('Last updated 7 min ago'), findsOneWidget);
    expect(find.text('28.50000, 77.20000'), findsOneWidget);
  });

  testWidgets('offline refresh: keeps the position, ages it, Retry works', (
    tester,
  ) async {
    remote.points = [_point(28.5, Duration.zero)];
    await _open(tester);
    remote.error = const NetworkException('offline');
    await _poll(tester);
    expect(find.textContaining('Could not refresh.'), findsOneWidget);
    expect(find.text('28.50000, 77.20000'), findsOneWidget);
    expect(find.text('This location may be outdated.'), findsNothing);

    now = now.add(const Duration(minutes: 3));
    await _poll(tester);
    expect(find.text('This location may be outdated.'), findsOneWidget);

    remote
      ..error = null
      ..points = [_point(28.6, Duration.zero)];
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not refresh.'), findsNothing);
    expect(find.text('28.60000, 77.20000'), findsOneWidget);
  });

  testWidgets('first load fails: fixed text, Retry and the starting point; '
      'never "nothing received"', (tester) async {
    remote.error = const ServerException('SQLSTATE secret', statusCode: 500);
    await _open(tester);
    expect(
      find.text('Could not load the live location. Try again.'),
      findsOneWidget,
    );
    expect(find.textContaining('SQLSTATE'), findsNothing);
    expect(find.textContaining(_noLive), findsNothing);
    expect(find.byKey(const ValueKey('sos-map-start')), findsOneWidget);
    expect(find.text('Acknowledge'), findsOneWidget);
  });

  testWidgets('the trail fails after the status: an error, not "no location"', (
    tester,
  ) async {
    remote
      ..points = [_point(28.5, Duration.zero)]
      ..trailError = const ServerException('no', statusCode: 500);
    await _open(tester);
    expect(find.textContaining('Could not load the live'), findsOneWidget);
    expect(find.textContaining(_noLive), findsNothing);
  });

  testWidgets('403 because it was resolved: last known position, polling '
      'stops', (tester) async {
    remote.points = [_point(28.5, Duration.zero)];
    await _open(tester);
    remote.error = _forbidden;
    sos.details = _alert(status: SosStatus.resolved);
    await _poll(tester);

    expect(find.text('This SOS has been resolved.'), findsOneWidget);
    expect(find.text('Last known location'), findsOneWidget);
    expect(find.text('28.50000, 77.20000'), findsOneWidget);
    expect(find.text('Live location'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(find.text('Acknowledge'), findsNothing);

    final calls = remote.statusCalls;
    await tester.pump(sosLocationRefreshInterval * 3);
    expect(remote.statusCalls, calls);
  });

  testWidgets('403 because I was removed: the alert and every location go', (
    tester,
  ) async {
    remote.points = [_point(28.5, Duration.zero)];
    await _open(tester);
    remote.error = _forbidden;
    sos.detailsError = _forbidden;
    await _poll(tester);

    expect(find.textContaining(_accessLost), findsOneWidget);
    expect(find.textContaining('28.5'), findsNothing);
    expect(find.textContaining('28.4'), findsNothing);
    expect(find.text('Need help'), findsNothing);
    expect(find.text('This SOS is active.'), findsNothing);

    final calls = remote.statusCalls;
    await tester.pump(sosLocationRefreshInterval * 3);
    expect(remote.statusCalls, calls);

    // Back in the circle: the old position was forgotten, not restored.
    sos.detailsError = null;
    remote
      ..error = null
      ..points = [];
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.textContaining(_noLive), findsOneWidget);
    expect(find.textContaining('28.5'), findsNothing);
  });

  testWidgets('removed, noticed by pull to refresh: the open alert goes too', (
    tester,
  ) async {
    remote.points = [_point(28.5, Duration.zero)];
    await _open(tester);
    remote.error = _forbidden;
    sos.detailsError = _forbidden;
    await tester.fling(
      find.text('This SOS is active.'),
      const Offset(0, 500),
      1000,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining(_accessLost), findsOneWidget);
    expect(find.textContaining('28.5'), findsNothing);
  });

  testWidgets('403 that cannot be explained (offline): keeps the position and '
      'asks again', (tester) async {
    remote.points = [_point(28.5, Duration.zero)];
    await _open(tester);
    remote.error = _forbidden;
    sos.detailsError = const NetworkException('offline');
    await _poll(tester);
    expect(find.textContaining('Could not refresh.'), findsOneWidget);
    expect(find.text('This SOS is active.'), findsOneWidget);

    final calls = remote.statusCalls;
    await _poll(tester);
    expect(remote.statusCalls, calls + 1);
  });

  testWidgets('my own SOS resolved by an admin: noticed from the status', (
    tester,
  ) async {
    sos.details = _alert(triggeredBy: sosTestMe);
    remote.points = [_point(28.5, Duration.zero)];
    await _open(tester);
    remote.status = SosStatus.resolved;
    sos.details = _alert(triggeredBy: sosTestMe, status: SosStatus.resolved);
    await _poll(tester);
    expect(find.text('This SOS has been resolved.'), findsOneWidget);
    expect(find.text('Last known location'), findsOneWidget);
  });

  testWidgets('opened after the resolve: the starting point, no requests', (
    tester,
  ) async {
    sos.details = _alert(status: SosStatus.resolved);
    await _open(tester);
    await tester.pump(sosLocationRefreshInterval * 2);
    expect(find.text('Where the SOS started'), findsOneWidget);
    expect(find.textContaining(_noLive), findsNothing);
    expect(remote.statusCalls, 0);
  });

  testWidgets('a 401 signs the user out', (tester) async {
    remote.error = const UnauthorizedException('no', statusCode: 401);
    await _open(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SosAlertScreen)),
    );
    expect(container.read(authSessionProvider).user, isNull);
  });

  testWidgets('every 20 s in the foreground only, at once on return', (
    tester,
  ) async {
    await _open(tester);
    expect(remote.statusCalls, 1);
    await _poll(tester);
    expect(remote.statusCalls, 2);

    await _lifecycle(tester, [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);
    await tester.pump(sosLocationRefreshInterval * 3);
    expect(remote.statusCalls, 2);

    await _lifecycle(tester, [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    await tester.pump();
    expect(remote.statusCalls, 3);
  });

  testWidgets('paused while covered, at once on return, stopped once closed', (
    tester,
  ) async {
    final router = await _open(tester);
    unawaited(router.push('/other'));
    await tester.pumpAndSettle();
    await tester.pump(sosLocationRefreshInterval * 3);
    expect(remote.statusCalls, 1);

    router.pop();
    await tester.pumpAndSettle();
    expect(remote.statusCalls, 2);

    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('START'), findsOneWidget);
    await tester.pump(sosLocationRefreshInterval * 3);
    expect(remote.statusCalls, 2);
  });

  testWidgets('Directions: one button, to the newest position with its age; '
      'a failure says so', (tester) async {
    remote.points = [_point(28.5, const Duration(minutes: 1))];
    await _open(tester);
    expect(find.text('Last seen 1 min ago'), findsOneWidget);
    expect(find.textContaining('Where the SOS was raised'), findsNothing);
    expect(find.text('Open in Google Maps'), findsNothing);
    await tester.tap(find.text('Directions'));
    await tester.pump();
    expect(maps, [directionsUri(28.5, 77.2)]);
    expect(find.textContaining('Could not open the map'), findsNothing);

    mapOpens = false;
    await tester.tap(find.text('Directions'));
    await tester.pump();
    expect(find.text('Could not open the map on this phone.'), findsOneWidget);
  });

  testWidgets('Directions: the starting position, also while the first live '
      'one is loading, then the live one', (tester) async {
    const start =
        'Where the SOS was raised, 1 hr ago. They may have moved '
        'since.';
    remote.gate = Completer<void>();
    await _open(tester, settle: false);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text(start), findsOneWidget);

    remote.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text(start), findsOneWidget);
    await tester.tap(find.text('Directions'));

    remote.points = [_point(28.5, Duration.zero)];
    await _poll(tester);
    expect(find.text(start), findsNothing);
    expect(find.text('Last seen just now'), findsOneWidget);
    await tester.tap(find.text('Directions'));
    await tester.pump();
    expect(maps, [directionsUri(28.4, 77.1), directionsUri(28.5, 77.2)]);
  });

  testWidgets('Directions to an outdated live position: they may have '
      'moved', (tester) async {
    remote
      ..isStale = true
      ..points = [_point(28.5, const Duration(minutes: 7))];
    await _open(tester);
    expect(
      find.text('Last seen 7 min ago. They may have moved since.'),
      findsOneWidget,
    );
  });

  testWidgets('Directions go once the SOS is resolved, the last position '
      'stays', (tester) async {
    remote.points = [_point(28.5, Duration.zero)];
    await _open(tester);
    expect(find.text('Directions'), findsOneWidget);

    sos.details = _alert(status: SosStatus.resolved);
    remote.error = _forbidden;
    await _poll(tester);
    expect(find.text('Last known location'), findsOneWidget);
    expect(find.text('Directions'), findsNothing);
  });

  testWidgets('no Directions to my own SOS, with a live position', (
    tester,
  ) async {
    sos.details = _alert(triggeredBy: sosTestMe);
    remote.points = [_point(28.5, Duration.zero)];
    await _open(tester);
    expect(find.text('Live location'), findsOneWidget);
    expect(find.text('Directions'), findsNothing);
  });

  test('map height: 40% of the screen, at least 220, at most 440', () {
    expect(sosMapHeight(800), 320);
    expect(sosMapHeight(400), 220);
    expect(sosMapHeight(1600), 440);
  });

  testWidgets('small screen with large text: no overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    remote
      ..isStale = true
      ..points = [_point(28.5, const Duration(minutes: 7))];
    await _open(tester, size: const Size(320, 640));
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
