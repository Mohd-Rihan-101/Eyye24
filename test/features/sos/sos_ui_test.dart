import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/core/utils/maps_launcher.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_providers.dart';
import 'package:eyye24_app/features/sos/domain/sos_alert.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';
import 'package:eyye24_app/features/sos/presentation/screens/sos_alert_screen.dart';
import 'package:eyye24_app/features/sos/presentation/screens/sos_live_screen.dart';

import '../../support/demo_test_doubles.dart';
import '../family/family_test_doubles.dart';
import 'sos_test_doubles.dart';

// Layout and state rendering of the real SOS screens, against a FAKE
// SosRemoteDataSource. Every test asserts that no HTTP request was made.

late FakeFamilyRemoteDataSource families;
late FakeSosRemoteDataSource sos;
late RecordingInterceptor api;
late List<Uri> opened;
late bool mapOpens;

const _longName =
    'The Extended Khan-Rodriguez Family Safe Circle For Weekend Trips '
    'And School Pickups';
const _longMessage =
    'Car broke down on the highway near the second toll plaza, phone '
    'battery is low, please call me as soon as you see this message and '
    'let the others know where I am.';

Widget _app(String initial) => ProviderScope(
  overrides: [
    ...familyTestOverrides(families),
    localStoreProvider.overrideWithValue(FakeLocalStore()),
    recordApiCalls(api),
    sosApiEnabledProvider.overrideWithValue(true),
    sosRemoteDataSourceProvider.overrideWithValue(sos),
    sosLocationRemoteDataSourceProvider.overrideWithValue(
      FakeSosLocationRemoteDataSource(),
    ),
    mapsApiKeyConfiguredProvider.overrideWith((ref) async => false),
    locationClockProvider.overrideWithValue(
      () => DateTime.utc(2026, 10, 20, 9, 8),
    ),
    mapsLauncherProvider.overrideWithValue((uri) async {
      opened.add(uri);
      return mapOpens;
    }),
  ],
  child: MaterialApp.router(
    theme: AppTheme.light,
    routerConfig: GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: RoutePaths.home,
          builder: (context, state) => const Text('HOME'),
        ),
        GoRoute(
          path: RoutePaths.sos,
          builder: (context, state) => const SosRouteScreen(),
        ),
        GoRoute(
          path: RoutePaths.sosAlert,
          builder: (context, state) => SosAlertScreen(
            familyId: state.pathParameters['familyId']!,
            sosId: state.pathParameters['sosId']!,
          ),
        ),
      ],
    ),
  ),
);

Future<void> _pump(
  WidgetTester tester,
  String initial, {
  Size size = const Size(800, 2000),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(_app(initial));
  await tester.pumpAndSettle();
}

Future<void> _openAlert(WidgetTester tester, {Size? size, double? scale}) =>
    _pump(
      tester,
      RoutePaths.sosAlertFor('10', '501'),
      size: size ?? const Size(800, 2000),
      textScale: scale ?? 1,
    );

void main() {
  setUp(() {
    families = FakeFamilyRemoteDataSource([
      const FamilyGroup(id: '10', name: 'The Smiths', typeValue: 'home'),
    ]);
    sos = FakeSosRemoteDataSource();
    api = RecordingInterceptor();
    opened = [];
    mapOpens = true;
  });

  tearDown(() => expect(api.requests, isEmpty));

  // CHANGED 2026-12-20 (one-tap SOS): the compose step (circle radio list,
  // message field, Review Alert) no longer exists. These replace its
  // layout tests with the one-tap screens on a small screen with large
  // text.
  group('one-tap screens: layout', () {
    const small = Size(320, 560);

    testWidgets('the countdown and its big Cancel fit a small screen with '
        'large text', (tester) async {
      await _pump(tester, RoutePaths.sos, size: small, textScale: 2);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('sos-countdown')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('sos-cancel')));
      expect(
        find.byKey(const ValueKey('sos-cancel')).hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('sos-cancel')));
      await tester.pumpAndSettle();
      expect(sos.triggers, isEmpty);
      expect(find.text('HOME'), findsOneWidget, reason: 'first screen: Home');
    });

    testWidgets('the sent screen with several long circle names, a partial '
        'failure and a skipped circle does not overflow', (tester) async {
      families = FakeFamilyRemoteDataSource([
        const FamilyGroup(id: '10', name: _longName),
        const FamilyGroup(id: '11', name: '$_longName 2'),
        const FamilyGroup(id: '12', name: '$_longName 3', membersCount: 1),
      ]);
      sos.triggerImpl = (familyId) async => familyId == '11'
          ? throw const NetworkException('offline')
          : sosTestAlert(familyId: familyId);
      await _pump(tester, RoutePaths.sos, size: small, textScale: 2);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Sent to 1 of 2 Safe Circles'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('sos-retry-failed')),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('sos-retry-failed')).hitTestable(),
        findsOneWidget,
      );
    });

    for (final (label, circles, heading) in [
      ('no circle', const <FamilyGroup>[], 'Create your Safe Circle first'),
      (
        'alone in the circle',
        const [FamilyGroup(id: '10', name: _longName, membersCount: 1)],
        'Add a family member first so someone can receive your alert',
      ),
    ]) {
      testWidgets('$label: the screen fits a small screen with large text', (
        tester,
      ) async {
        families = FakeFamilyRemoteDataSource(circles);
        await _pump(tester, RoutePaths.sos, size: small, textScale: 2);
        expect(tester.takeException(), isNull);
        expect(find.text(heading), findsOneWidget);
        expect(sos.triggers, isEmpty);
      });
    }
  });
  group('Directions to where the SOS was raised', () {
    SosAlert located({
      String triggeredBy = '7',
      SosStatus status = SosStatus.active,
    }) => SosAlert(
      sosId: '501',
      familyId: '10',
      triggeredBy: triggeredBy,
      status: status,
      latitude: 28.4595,
      longitude: 77.0266,
      triggeredAt: DateTime.utc(2026, 10, 20, 9),
    );

    testWidgets('active, from another member: labelled as the starting '
        'position, never as current; a failure says so', (tester) async {
      sos.details = located();
      await _openAlert(tester);
      expect(
        find.text(
          'Where the SOS was raised, 8 min ago. They may have moved since.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Directions'));
      await tester.pump();
      expect(opened, [directionsUri(28.4595, 77.0266)]);
      expect(find.byType(SnackBar), findsNothing);

      mapOpens = false;
      await tester.tap(find.text('Directions'));
      await tester.pump();
      expect(
        find.text('Could not open the map on this phone.'),
        findsOneWidget,
      );
    });

    for (final (label, alert) in [
      ('no location', sosTestAlert(triggeredBy: '7')),
      ('raised by me', located(triggeredBy: sosTestMe)),
      ('resolved', located(status: SosStatus.resolved)),
    ]) {
      testWidgets('$label: none', (tester) async {
        sos.details = alert;
        await _openAlert(tester);
        expect(find.text('LOCATION WHEN RAISED'), findsOneWidget);
        expect(find.text('Directions'), findsNothing);
      });
    }

    testWidgets('fits a small screen with large text', (tester) async {
      sos.details = located();
      await _openAlert(tester, size: const Size(320, 640), scale: 1.6);
      await tester.scrollUntilVisible(
        find.text('Directions'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Directions'), findsOneWidget);
    });
  });

  group('alert screen states', () {
    testWidgets('active, raised by another member: Acknowledge with an '
        'explanation; ordinary member cannot resolve', (tester) async {
      sos.details = sosTestAlert(triggeredBy: '7');
      await _openAlert(tester);

      expect(find.text('This SOS is active.'), findsOneWidget);
      expect(
        find.text('A member of your Safe Circle needs help.'),
        findsOneWidget,
      );
      expect(find.text('Acknowledge'), findsOneWidget);
      expect(
        find.textContaining('stays active until it is resolved'),
        findsOneWidget,
      );
      expect(find.text('Mark as Resolved'), findsNothing);
      expect(find.text('You acknowledged this alert.'), findsNothing);
    });

    testWidgets('acknowledged: still shown as active, never as resolved', (
      tester,
    ) async {
      sos.details = sosTestAlert(triggeredBy: '7');
      await _openAlert(tester);
      await tester.tap(find.text('Acknowledge'));
      await tester.pumpAndSettle();

      expect(find.text('This SOS is active.'), findsOneWidget);
      expect(find.text('You acknowledged this alert.'), findsOneWidget);
      expect(
        find.text('It stays active until it is resolved.'),
        findsOneWidget,
      );
      expect(find.text('This SOS has been resolved.'), findsNothing);
      expect(find.text('RESOLVED'), findsNothing);
      expect(find.text('Acknowledge'), findsNothing);
    });

    testWidgets('raised by me: resolve action, no Acknowledge', (tester) async {
      await _openAlert(tester);
      expect(
        find.text(
          'Your Safe Circle has been alerted. Resolve it once you '
          'are safe.',
        ),
        findsOneWidget,
      );
      expect(find.text("I'm Safe — Resolve"), findsOneWidget);
      expect(find.text('Acknowledge'), findsNothing);
    });

    testWidgets('resolved: calm, complete, no actions; resolved time only '
        'when the server sent one', (tester) async {
      sos.details = sosTestAlert(
        triggeredBy: '7',
        status: SosStatus.resolved,
        resolvedAt: DateTime.utc(2026, 10, 20, 10),
      );
      await _openAlert(tester);

      expect(find.text('This SOS has been resolved.'), findsOneWidget);
      expect(find.text('No further action is needed.'), findsOneWidget);
      expect(find.text('RESOLVED'), findsOneWidget);
      expect(find.text('Acknowledge'), findsNothing);
      expect(find.text('Mark as Resolved'), findsNothing);
      expect(find.text("I'm Safe — Resolve"), findsNothing);
    });

    testWidgets('resolved without resolved_at shows no resolved time', (
      tester,
    ) async {
      sos.details = sosTestAlert(status: SosStatus.resolved);
      await _openAlert(tester);
      expect(find.text('This SOS has been resolved.'), findsOneWidget);
      expect(find.text('RESOLVED'), findsNothing);
    });

    testWidgets('a long message wraps without overflow on a small screen '
        'with large text', (tester) async {
      sos.details = SosAlert(
        sosId: '501',
        familyId: '10',
        triggeredBy: '7',
        status: SosStatus.active,
        message: _longMessage,
        triggeredAt: DateTime.utc(2026, 10, 20, 9),
      );
      await _openAlert(tester, size: const Size(320, 640), scale: 1.6);
      // Below the fold here: the details scroll while the action stays put.
      await tester.scrollUntilVisible(
        find.text(_longMessage),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text(_longMessage), findsOneWidget);
      expect(find.text('Acknowledge').hitTestable(), findsOneWidget);
    });

    testWidgets('a failed load shows the reason and Retry loads the alert', (
      tester,
    ) async {
      sos.detailsError = const NetworkException(
        'Unable to connect. Please check your internet connection and try '
        'again.',
      );
      await _openAlert(tester);
      expect(find.textContaining('Unable to connect'), findsOneWidget);
      expect(find.text('Acknowledge'), findsNothing);

      sos.detailsError = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(sos.detailCalls, ['501', '501']);
      expect(find.text('This SOS is active.'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });
  });
}
