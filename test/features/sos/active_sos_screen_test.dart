import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/notifications/presentation/screens/notification_center_screen.dart';
import 'package:eyye24_app/features/sos/domain/active_sos_alert.dart';
import 'package:eyye24_app/features/sos/presentation/providers/active_sos_list_controller.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';
import 'package:eyye24_app/features/sos/presentation/screens/active_sos_screen.dart';

import '../family/family_test_doubles.dart';
import 'sos_test_doubles.dart';

// Made-up people and places, and a fake SOS API, only.

late FakeSosRemoteDataSource sos;
late List<Uri> maps;

ActiveSosAlert _alert({
  String sosId = '501',
  String familyId = '12',
  String? circle = 'Test Circle',
  String? sender = 'Test Sender',
  bool mine = false,
  bool located = true,
  bool acknowledged = false,
  int ackCount = 0,
}) => ActiveSosAlert(
  sosId: sosId,
  familyId: familyId,
  familyName: circle,
  triggeredByName: sender,
  raisedByMe: mine,
  latitude: located ? 28.4595 : null,
  longitude: located ? 77.0266 : null,
  triggeredAt: DateTime.now().subtract(const Duration(minutes: 5, seconds: 20)),
  acknowledgedByMe: acknowledged,
  ackCount: ackCount,
);

/// A start page that pushes the list, or Notifications with [apiOn].
Future<GoRouter> _pump(
  WidgetTester tester, {
  String open = RoutePaths.sosActive,
  bool apiOn = true,
  bool settle = true,
}) async {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const Scaffold(body: Text('START')),
      ),
      GoRoute(
        path: RoutePaths.sosActive,
        builder: (context, state) => const ActiveSosScreen(),
      ),
      GoRoute(
        path: RoutePaths.notifications,
        builder: (context, state) => const NotificationCenterScreen(),
      ),
      GoRoute(
        path: RoutePaths.sosAlert,
        builder: (context, state) => Scaffold(
          body: Text(
            'ALERT ${state.pathParameters['familyId']}/'
            '${state.pathParameters['sosId']}',
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...familyTestOverrides(FakeFamilyRemoteDataSource()),
        notificationHistoryRemoteDataSourceProvider.overrideWithValue(null),
        sosApiEnabledProvider.overrideWithValue(apiOn),
        sosRemoteDataSourceProvider.overrideWithValue(apiOn ? sos : null),
        sosMapLauncherProvider.overrideWithValue((uri) async {
          maps.add(uri);
          return true;
        }),
      ],
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    ),
  );
  unawaited(router.push(open));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }
  return router;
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
    sos = FakeSosRemoteDataSource();
    maps = [];
  });

  testWidgets('loading, then the rows in the server order', (tester) async {
    sos
      ..activeGate = Completer<void>()
      ..active = [
        _alert(acknowledged: true, ackCount: 2),
        _alert(sosId: '400', familyId: '13', circle: 'Second Circle'),
      ];
    await _pump(tester, settle: false);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Test Circle'), findsNothing);

    sos.activeGate!.complete();
    await tester.pumpAndSettle();

    expect(find.text('Test Circle'), findsOneWidget);
    expect(find.text('Test Sender'), findsNWidgets(2));
    expect(find.text('5 min ago'), findsNWidgets(2));
    expect(find.text('Active'), findsNWidgets(2));
    // Only the first row is acknowledged.
    expect(find.text('Acknowledged'), findsOneWidget);
    expect(find.text('2 acknowledged'), findsOneWidget);
    expect(find.textContaining('0 acknowledged'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Test Circle')).dy,
      lessThan(tester.getTopLeft(find.text('Second Circle')).dy),
    );
    expect(sos.activeCalls, 1);
  });

  testWidgets('sender: "You" for my own, a neutral text without a name', (
    tester,
  ) async {
    sos.active = [
      _alert(mine: true, sender: 'My Name'),
      _alert(sosId: '502', sender: null),
    ];
    await _pump(tester);
    expect(find.text('You'), findsOneWidget);
    expect(find.text('My Name'), findsNothing);
    expect(find.text('A member of this Safe Circle'), findsOneWidget);
  });

  testWidgets('empty state', (tester) async {
    await _pump(tester);
    expect(find.text('No active SOS in your circles'), findsOneWidget);
  });

  testWidgets('first load fails: fixed error with Retry, which loads it', (
    tester,
  ) async {
    sos.activeError = const ServerException('SQLSTATE secret', statusCode: 500);
    await _pump(tester);
    expect(find.textContaining('Our server is having trouble'), findsOneWidget);
    expect(find.textContaining('SQLSTATE'), findsNothing);
    expect(find.text('No active SOS in your circles'), findsNothing);

    sos
      ..activeError = null
      ..active = [_alert()];
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Test Circle'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('a failed pull-to-refresh keeps the rows and says so', (
    tester,
  ) async {
    sos.active = [_alert()];
    await _pump(tester);

    sos.activeError = const NetworkException('offline');
    await tester.fling(find.text('Test Circle'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(sos.activeCalls, 2);
    expect(find.textContaining('Could not refresh'), findsOneWidget);
    expect(find.text('Test Circle'), findsOneWidget);

    sos
      ..activeError = null
      ..active = [];
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not refresh'), findsNothing);
    expect(find.text('No active SOS in your circles'), findsOneWidget);
  });

  // CHANGED 2026-12-24 (live SOS location): it used to open a fixed Google
  // Maps pin; the alert screen now has the live map and its own link.
  testWidgets('"View on map" only with coordinates; opens the alert with '
      'its live map, not another app', (tester) async {
    sos.active = [
      _alert(),
      _alert(sosId: '502', located: false),
    ];
    await _pump(tester);
    expect(find.text('View on map'), findsOneWidget);
    expect(find.text('Location not shared'), findsOneWidget);

    await tester.tap(find.text('View on map'));
    await tester.pumpAndSettle();
    expect(find.text('ALERT 12/501'), findsOneWidget);
    expect(maps, isEmpty);
  });

  testWidgets('a row opens its SOS alert; paused while covered, refreshed on '
      'return, stopped once closed', (tester) async {
    sos.active = [
      _alert(),
      _alert(sosId: '400', familyId: '13', circle: 'Second Circle'),
    ];
    final router = await _pump(tester);

    await tester.tap(find.text('Second Circle'));
    await tester.pumpAndSettle();
    expect(find.text('ALERT 13/400'), findsOneWidget);
    expect(sos.acknowledgeCalls, isEmpty);
    await tester.pump(activeSosRefreshInterval * 3);
    expect(sos.activeCalls, 1);

    // Resolved meanwhile: gone as soon as the list is shown again.
    sos.active = [_alert()];
    router.pop();
    await tester.pumpAndSettle();
    expect(sos.activeCalls, 2);
    expect(find.text('Second Circle'), findsNothing);

    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('START'), findsOneWidget);
    await tester.pump(activeSosRefreshInterval * 3);
    expect(sos.activeCalls, 2);
  });

  testWidgets('refreshes every 30 s in the foreground only', (tester) async {
    await _pump(tester);
    expect(sos.activeCalls, 1);
    await tester.pump(const Duration(seconds: 30));
    expect(sos.activeCalls, 2);

    await _lifecycle(tester, [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);
    await tester.pump(activeSosRefreshInterval * 3);
    expect(sos.activeCalls, 2);

    await _lifecycle(tester, [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    expect(sos.activeCalls, 3);
  });

  testWidgets('a lower ack_count than before (a member left) is shown as is', (
    tester,
  ) async {
    sos.active = [_alert(ackCount: 2)];
    await _pump(tester);
    expect(find.text('2 acknowledged'), findsOneWidget);

    sos.active = [_alert(ackCount: 1)];
    await tester.pump(activeSosRefreshInterval);
    await tester.pumpAndSettle();
    expect(find.text('1 acknowledged'), findsOneWidget);
    expect(find.text('2 acknowledged'), findsNothing);

    sos.active = [_alert()];
    await tester.pump(activeSosRefreshInterval);
    await tester.pumpAndSettle();
    expect(find.textContaining('acknowledged'), findsNothing);
  });

  testWidgets('a 401 signs the user out; a 403 does not', (tester) async {
    for (final (status, signedIn) in [(403, true), (401, false)]) {
      sos.activeError = UnauthorizedException('no', statusCode: status);
      await _pump(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ActiveSosScreen)),
      );
      expect(
        container.read(authSessionProvider).user != null,
        signedIn,
        reason: '$status',
      );
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('SOS API off: says so, nothing is requested', (tester) async {
    await _pump(tester, apiOn: false);
    expect(find.textContaining('not available in this build'), findsOneWidget);
    expect(sos.activeCalls, 0);
  });

  group('Notifications top bar', () {
    testWidgets('API on: the action opens the list; no request until then', (
      tester,
    ) async {
      await _pump(tester, open: RoutePaths.notifications);
      expect(find.byTooltip('Active SOS'), findsOneWidget);
      expect(sos.activeCalls, 0);

      await tester.tap(find.byTooltip('Active SOS'));
      await tester.pumpAndSettle();
      expect(find.byType(ActiveSosScreen), findsOneWidget);
      expect(sos.activeCalls, 1);
    });

    testWidgets('API off: no action', (tester) async {
      await _pump(tester, open: RoutePaths.notifications, apiOn: false);
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.byTooltip('Active SOS'), findsNothing);
    });
  });

  group('small screen with a large font: no overflow', () {
    void small(WidgetTester tester) {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }

    testWidgets('rows', (tester) async {
      small(tester);
      sos.active = [
        _alert(
          circle: 'A very long made-up Safe Circle name for this test',
          sender: 'A very long made-up sender name for this test',
          acknowledged: true,
          ackCount: 12,
        ),
        _alert(sosId: '502', sender: null, located: false),
      ];
      await _pump(tester);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('Location not shared'), 200);
      expect(tester.takeException(), isNull);
    });

    testWidgets('empty', (tester) async {
      small(tester);
      await _pump(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('error, with Retry reachable', (tester) async {
      small(tester);
      sos.activeError = const NetworkException('offline');
      await _pump(tester);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Retry'));
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(sos.activeCalls, 2);
    });
  });
}
