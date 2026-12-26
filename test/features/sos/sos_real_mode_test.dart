import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/demo/demo_mode.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/location/domain/location_access.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_providers.dart';
import 'package:eyye24_app/features/notifications/domain/notification_payload.dart';
import 'package:eyye24_app/features/notifications/presentation/notification_tap_router.dart';
import 'package:eyye24_app/features/sos/domain/sos_mode.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';
import 'package:eyye24_app/features/sos/presentation/screens/sos_alert_screen.dart';
import 'package:eyye24_app/features/sos/presentation/screens/sos_live_screen.dart';

import '../../support/demo_test_doubles.dart';
import '../family/family_test_doubles.dart';
import '../location/location_test_doubles.dart';
import 'sos_test_doubles.dart';

// Phase 2 (docs/SOS_AUDIT_V2.md): production is always the real SOS, the
// location is attached when ready and never delays the alert, every result
// is an honest state with fixed app text, retry rules, and 401 -> Login.
// Everything runs against FAKES: a RecordingInterceptor blocks and records
// any real HTTP request, and every test asserts it saw none.

final _now = DateTime.utc(2026, 12, 7, 12);

DeviceFix _fix({
  double lat = 28.4595,
  double lng = 77.0266,
  Duration age = const Duration(seconds: 10),
  bool mocked = false,
}) => DeviceFix(
  latitude: lat,
  longitude: lng,
  accuracy: 12,
  timestamp: _now.subtract(age),
  isMocked: mocked,
);

late FakeFamilyRemoteDataSource families;
late FakeSosRemoteDataSource sos;
late FakeDeviceLocationService location;
late RecordingInterceptor api;

/// A PRODUCTION build by default: SOS is resolved by the real rule
/// (`sosModeProvider`), never overridden directly.
Widget _app({
  bool production = true,
  bool sosFlag = false,
  bool demoMode = false,
  String initial = '/',
}) => ProviderScope(
  overrides: [
    ...familyTestOverrides(families),
    localStoreProvider.overrideWithValue(FakeLocalStore()),
    recordApiCalls(api),
    sosIsProductionBuildProvider.overrideWithValue(production),
    sosApiFlagProvider.overrideWithValue(sosFlag),
    demoModeProvider.overrideWithValue(demoMode),
    sosRemoteDataSourceProvider.overrideWith(
      (ref) => ref.watch(sosApiEnabledProvider) ? sos : null,
    ),
    sosLocationRemoteDataSourceProvider.overrideWithValue(
      FakeSosLocationRemoteDataSource(),
    ),
    deviceLocationServiceProvider.overrideWithValue(location),
    sosClockProvider.overrideWithValue(() => _now),
    allowMockLocationsProvider.overrideWithValue(false),
  ],
  child: MaterialApp.router(
    theme: AppTheme.light,
    routerConfig: GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => context.push(RoutePaths.sos),
                child: const Text('OPEN SOS'),
              ),
            ),
          ),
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

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.pump();
  await tester.tap(find.text(text));
  await tester.pump();
}

Future<void> _open(
  WidgetTester tester, {
  bool production = true,
  bool sosFlag = false,
  bool demoMode = false,
}) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    _app(production: production, sosFlag: sosFlag, demoMode: demoMode),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('OPEN SOS'));
  await tester.pumpAndSettle();
}

// CHANGED 2026-12-20 (one-tap SOS): no Review / Send SOS Alert steps;
// the countdown starts when /sos opens.
/// The full countdown → result.
Future<void> _sendThroughCountdown(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

AuthSessionStatus _authStatus(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(Scaffold).first),
).read(authSessionProvider).status;

void main() {
  setUp(() {
    families = FakeFamilyRemoteDataSource([
      const FamilyGroup(id: '10', name: 'The Smiths', typeValue: 'home'),
    ]);
    sos = FakeSosRemoteDataSource();
    location = FakeDeviceLocationService();
    api = RecordingInterceptor();
  });

  tearDown(() => expect(api.requests, isEmpty));

  group('production is always real: demo unreachable', () {
    test('resolveSosMode: production is live for EVERY combination of '
        'EYYE24_SOS_API, EYYE24_DEMO and debug/release', () {
      for (final sosFlag in [true, false]) {
        for (final demoFlag in <bool?>[true, false, null]) {
          for (final release in [true, false]) {
            final demoMode = resolveDemoMode(
              isProduction: true,
              isReleaseBuild: release,
              demoFlag: demoFlag,
            );
            // Even a demo mode that were somehow on cannot select the demo.
            for (final demo in {demoMode, true}) {
              expect(
                resolveSosMode(
                  isProduction: true,
                  sosApiFlag: sosFlag,
                  demoMode: demo,
                ),
                SosMode.live,
                reason: 'sos=$sosFlag demo=$demoFlag release=$release',
              );
            }
          }
        }
      }
    });

    test('resolveSosMode outside production: the flag selects live, demo '
        'only with demo mode, otherwise unavailable', () {
      SosMode mode(bool flag, bool demo) =>
          resolveSosMode(isProduction: false, sosApiFlag: flag, demoMode: demo);
      expect(mode(true, true), SosMode.live);
      expect(mode(true, false), SosMode.live);
      expect(mode(false, true), SosMode.demo);
      expect(mode(false, false), SosMode.unavailable);
    });

    test('dart_defines/production.json selects production (so SOS is live) '
        'and was not changed', () {
      final defines =
          (jsonDecode(File('dart_defines/production.json').readAsStringSync())
                  as Map)
              .cast<String, Object?>();
      expect(defines, {'APP_ENV': 'production', 'EYYE24_DEMO': 'false'});
    });

    test('providers: a production build uses the SOS API whatever the flag '
        'and demo mode say, and the notification tap opens the alert', () {
      for (final flag in [true, false]) {
        for (final demo in [true, false]) {
          final container = ProviderContainer(
            overrides: [
              sosIsProductionBuildProvider.overrideWithValue(true),
              sosApiFlagProvider.overrideWithValue(flag),
              demoModeProvider.overrideWithValue(demo),
            ],
          );
          addTearDown(container.dispose);
          expect(container.read(sosModeProvider), SosMode.live);
          expect(container.read(sosApiEnabledProvider), isTrue);

          final destination = resolveNotificationDestination(
            NotificationPayload.fromData(const {
              'type': 'sos',
              'family_id': '10',
              'sos_id': '501',
            }),
            sosApiEnabled: container.read(sosApiEnabledProvider),
          );
          expect(destination.route, RoutePaths.home);
          expect(destination.pushed, RoutePaths.sosAlertFor('10', '501'));
        }
      }
    });

    test('the real build values: AppConfig production rule holds for this '
        'binary', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(
        container.read(sosIsProductionBuildProvider),
        AppConfig.isProduction,
      );
      if (AppConfig.isProduction) {
        expect(container.read(sosApiEnabledProvider), isTrue);
      }
    });

    for (final flag in [true, false]) {
      for (final demo in [true, false]) {
        testWidgets('production, EYYE24_SOS_API=$flag, demo mode=$demo: /sos '
            'is the real flow, never the demo', (tester) async {
          await _open(tester, sosFlag: flag, demoMode: demo);
          // CHANGED 2026-12-20 (one-tap SOS): the countdown screen's
          // fixed explanation replaces the compose step's REAL notice.
          expect(
            find.textContaining('Your Safe Circle will be alerted'),
            findsOneWidget,
          );
          expect(find.byKey(const ValueKey('sos-countdown')), findsOneWidget);
          expect(find.text('What is the emergency?'), findsNothing);
          expect(find.textContaining('Demo mode'), findsNothing);
          expect(
            find.textContaining('not available in this build'),
            findsNothing,
          );
          await _tap(tester, 'Cancel');
          await tester.pumpAndSettle();
          expect(sos.triggers, isEmpty);
        });
      }
    }

    testWidgets('development without the flag or demo mode: an honest "not '
        'available" screen, not the demo', (tester) async {
      await _open(tester, production: false);
      expect(
        find.textContaining('not available in this build'),
        findsOneWidget,
      );
      expect(find.text('What is the emergency?'), findsNothing);
      expect(find.byKey(const ValueKey('sos-countdown')), findsNothing);
    });
  });

  group('location', () {
    testWidgets('present: a fresh fix is sent with the alert and the sent '
        'screen says so', (tester) async {
      location.current = _fix();
      await _open(tester);
      await _sendThroughCountdown(tester);

      expect(sos.triggerLocations, [(lat: 28.4595, lng: 77.0266)]);
      expect(find.text('SOS alert sent'), findsOneWidget);
      expect(find.text('Location included'), findsOneWidget);
      expect(location.requestCount, 0, reason: 'never prompts');
      expect(find.byKey(const ValueKey('sos-allow-location')), findsNothing);
    });

    // CHANGED 2026-12-20 (one-tap SOS): nothing is shown or asked before
    // the send; the "Allow Location" prompt comes after it.
    testWidgets('permission denied: the alert is still sent, without '
        'location, and nothing prompts during the countdown', (tester) async {
      location.access = const LocationAccess(LocationAccessStatus.denied);
      location.current = _fix();
      await _open(tester);
      expect(find.text('Allow Location'), findsNothing);

      await _sendThroughCountdown(tester);
      expect(sos.triggers, hasLength(1));
      expect(sos.triggerLocations, [null]);
      expect(location.requestCount, 0);
      expect(location.currentPositionCalls, isEmpty);
      expect(find.text('SOS alert sent'), findsOneWidget);
      expect(
        find.text(
          'Sent without your location. Location permission is off for '
          'EYYE24.',
        ),
        findsOneWidget,
      );
      expect(find.text('Allow Location'), findsOneWidget);
      expect(location.requestCount, 0, reason: 'only when tapped');
    });

    // CHANGED 2026-12-20 (one-tap SOS): the offer comes after the send.
    testWidgets('location services off: sent without location; the sent '
        'screen then offers to open the location settings', (tester) async {
      location.access = const LocationAccess(
        LocationAccessStatus.serviceDisabled,
      );
      await _open(tester);
      await _sendThroughCountdown(tester);
      expect(sos.triggerLocations, [null]);
      expect(find.text('SOS alert sent'), findsOneWidget);
      expect(
        find.textContaining('Location is turned off on this phone'),
        findsOneWidget,
      );

      await _tap(tester, 'Turn On Location');
      expect(location.openedLocationSettings, 1);
    });

    // CHANGED 2026-12-20 (one-tap SOS): the prompt is after the send.
    testWidgets('Allow Location asks for permission only when tapped, after '
        'the alert was sent', (tester) async {
      location.access = const LocationAccess(LocationAccessStatus.denied);
      location.afterRequest = grantedPrecise;
      await _open(tester);
      await _sendThroughCountdown(tester);
      expect(location.requestCount, 0);
      await _tap(tester, 'Allow Location');
      await tester.pumpAndSettle();
      expect(location.requestCount, 1);
      expect(sos.triggers, hasLength(1), reason: 'nothing resent');
      expect(find.text('Allow Location'), findsNothing);
    });

    testWidgets('slow fix: the alert goes out when the countdown ends, '
        'without location; the late fix is ignored', (tester) async {
      location.currentCompleter = Completer<DeviceFix?>();
      await _open(tester);
      await _sendThroughCountdown(tester);

      expect(sos.triggers, hasLength(1));
      expect(sos.triggerLocations, [null]);
      expect(find.text('SOS alert sent'), findsOneWidget);

      location.currentCompleter!.complete(_fix());
      await tester.pumpAndSettle();
      expect(sos.triggers, hasLength(1), reason: 'no second alert');
      expect(sos.triggerLocations, [null]);
    });

    testWidgets('a recent cached fix is used when no fresh one is ready', (
      tester,
    ) async {
      location.lastKnown = _fix(
        lat: 12.5,
        lng: 77.5,
        age: const Duration(seconds: 30),
      );
      await _open(tester);
      await _sendThroughCountdown(tester);
      expect(sos.triggerLocations, [(lat: 12.5, lng: 77.5)]);
    });

    testWidgets('an old cached fix or a mock location is never sent as the '
        'current location', (tester) async {
      location.lastKnown = _fix(age: const Duration(minutes: 10));
      location.current = _fix(mocked: true);
      await _open(tester);
      await _sendThroughCountdown(tester);
      expect(sos.triggerLocations, [null]);
      expect(find.text('SOS alert sent'), findsOneWidget);
    });
  });

  group('honest result states and retry', () {
    testWidgets('offline: "not sent", Send Again sends at once (no '
        'countdown) and succeeds', (tester) async {
      var calls = 0;
      sos.triggerImpl = (familyId) async {
        if (calls++ == 0) throw const NetworkException('raw');
        return sosTestAlert(familyId: familyId);
      };
      await _open(tester);
      await _sendThroughCountdown(tester);

      expect(
        find.text("You're offline. Your alert was not sent"),
        findsOneWidget,
      );
      expect(find.textContaining('Nobody was alerted'), findsOneWidget);
      expect(find.text('SOS alert sent'), findsNothing);

      await _tap(tester, 'Send Again');
      await tester.pump();
      expect(sos.triggers, hasLength(2), reason: 'sent at once, no countdown');
      await tester.pumpAndSettle();
      expect(find.text('SOS alert sent'), findsOneWidget);
    });

    testWidgets('a fix that arrives after a failed send is used only by the '
        'next Send Again, never added to the earlier request', (tester) async {
      var calls = 0;
      sos.triggerImpl = (familyId) async {
        if (calls++ == 0) throw const NetworkException('raw');
        return sosTestAlert(familyId: familyId);
      };
      location.currentCompleter = Completer<DeviceFix?>();
      await _open(tester);
      await _sendThroughCountdown(tester);
      expect(sos.triggerLocations, [null]);

      // The fix arrives while the failed screen is shown.
      location.currentCompleter!.complete(_fix(lat: 1, lng: 2));
      await tester.pumpAndSettle();
      expect(sos.triggers, hasLength(1));

      await _tap(tester, 'Send Again');
      await tester.pumpAndSettle();
      expect(sos.triggerLocations, [null, (lat: 1.0, lng: 2.0)]);
      expect(find.text('Location included'), findsOneWidget);
    });

    testWidgets('a double tap on Send Again sends one alert', (tester) async {
      var calls = 0;
      final pending = Completer<void>();
      sos.triggerImpl = (familyId) async {
        if (calls++ == 0) throw const NetworkException('raw');
        await pending.future;
        return sosTestAlert(familyId: familyId);
      };
      await _open(tester);
      await _sendThroughCountdown(tester);

      await tester.ensureVisible(find.text('Send Again'));
      await tester.tap(find.text('Send Again'));
      await tester.tap(find.text('Send Again'), warnIfMissed: false);
      await tester.pump();
      expect(find.text('Sending…'), findsOneWidget);
      pending.complete();
      await tester.pumpAndSettle();
      expect(sos.triggers, hasLength(2));
      expect(find.text('SOS alert sent'), findsOneWidget);
    });

    testWidgets('may have been sent: Send Again needs an explicit confirm '
        'that warns about a double alert; Cancel sends nothing', (
      tester,
    ) async {
      var calls = 0;
      sos.triggerImpl = (familyId) async {
        if (calls++ == 0) throw const RequestTimeoutException('raw');
        return sosTestAlert(familyId: familyId);
      };
      await _open(tester);
      await _sendThroughCountdown(tester);
      expect(find.text('Your alert may not have been sent'), findsOneWidget);
      expect(
        find.textContaining('alert your Safe Circle twice'),
        findsOneWidget,
      );

      await _tap(tester, 'Send Again');
      await tester.pumpAndSettle();
      expect(find.text('Send the alert again?'), findsOneWidget);
      expect(find.textContaining('alert them twice'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(sos.triggers, hasLength(1));
      expect(find.text('Your alert may not have been sent'), findsOneWidget);

      await _tap(tester, 'Send Again');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Send Again'));
      await tester.pumpAndSettle();
      expect(sos.triggers, hasLength(2));
      expect(find.text('SOS alert sent'), findsOneWidget);
    });

    for (final (error, title) in <(Object, String)>[
      (
        const ServerException(
          'SQLSTATE[23000] /var/www/app.php',
          statusCode: 500,
        ),
        'Your alert may not have been sent',
      ),
      (
        const ServerException('SQLSTATE[23000] /var/www/app.php'),
        'Your alert may not have been sent',
      ),
      (
        const UnauthorizedException(
          'SQLSTATE[23000] /var/www/app.php',
          statusCode: 403,
        ),
        'Your alert was not sent',
      ),
      (
        const ServerException(
          'SQLSTATE[23000] /var/www/app.php',
          statusCode: 429,
          retryAfterSeconds: 30,
        ),
        'Your alert was not sent',
      ),
      (
        const ServerException(
          'SQLSTATE[23000] /var/www/app.php',
          statusCode: 404,
        ),
        'Your alert was not sent',
      ),
    ]) {
      testWidgets('$error: "$title", and raw server text is never shown', (
        tester,
      ) async {
        sos.triggerImpl = (_) async => throw error;
        await _open(tester);
        await _sendThroughCountdown(tester);
        expect(find.text(title), findsOneWidget);
        expect(find.textContaining('SQLSTATE'), findsNothing);
        expect(find.textContaining('/var/www'), findsNothing);
        expect(find.text('SOS alert sent'), findsNothing);
        expect(find.text('Send Again'), findsOneWidget);
      });
    }

    testWidgets('429 says when to try again', (tester) async {
      sos.triggerImpl = (_) async => throw const ServerException(
        'Too Many Attempts.',
        statusCode: 429,
        retryAfterSeconds: 30,
      );
      await _open(tester);
      await _sendThroughCountdown(tester);
      expect(find.textContaining('Try again in 30 seconds.'), findsOneWidget);
    });

    testWidgets('"Alert sent" only after the server confirms', (tester) async {
      final pending = Completer<void>();
      sos.triggerImpl = (familyId) async {
        await pending.future;
        return sosTestAlert(familyId: familyId);
      };
      await _open(tester);
      // CHANGED 2026-12-20 (one-tap SOS): the countdown starts on open.
      await tester.pump(const Duration(seconds: 3));
      // The spinner animates while waiting, so no pumpAndSettle here.
      await tester.pump(const Duration(seconds: 20));
      expect(find.text('Sending…'), findsOneWidget);
      expect(find.text('SOS alert sent'), findsNothing);
      pending.complete();
      await tester.pumpAndSettle();
      expect(find.text('SOS alert sent'), findsOneWidget);
    });
  });

  group('401 -> Login', () {
    testWidgets('a 401 on send ends the session (the router then opens '
        'Login) and offers no resend', (tester) async {
      sos.triggerImpl = (_) async => throw const UnauthorizedException(
        'Unauthenticated.',
        statusCode: 401,
      );
      await _open(tester);
      expect(_authStatus(tester), AuthSessionStatus.authenticated);
      await _sendThroughCountdown(tester);

      expect(_authStatus(tester), AuthSessionStatus.unauthenticated);
      expect(find.text('Your alert was not sent'), findsOneWidget);
      expect(find.textContaining('session has expired'), findsOneWidget);
      expect(find.text('Send Again'), findsNothing);
      expect(find.text('Unauthenticated.'), findsNothing);
    });

    testWidgets('a 403 on send keeps the session', (tester) async {
      sos.triggerImpl = (_) async =>
          throw const UnauthorizedException('Forbidden.', statusCode: 403);
      await _open(tester);
      await _sendThroughCountdown(tester);
      expect(_authStatus(tester), AuthSessionStatus.authenticated);
      expect(
        find.textContaining("can't send alerts to this Safe Circle"),
        findsOneWidget,
      );
    });

    testWidgets('a 401 loading an alert (e.g. from a notification tap) ends '
        'the session', (tester) async {
      sos.detailsError = const UnauthorizedException(
        'Unauthenticated.',
        statusCode: 401,
      );
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(initial: RoutePaths.sosAlertFor('10', '501')),
      );
      await tester.pumpAndSettle();
      expect(_authStatus(tester), AuthSessionStatus.unauthenticated);
      expect(find.text('Unauthenticated.'), findsNothing);
    });

    testWidgets('a 401 acknowledging an alert ends the session', (
      tester,
    ) async {
      sos.details = sosTestAlert(triggeredBy: '7');
      sos.acknowledgeError = const UnauthorizedException(
        'Unauthenticated.',
        statusCode: 401,
      );
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(initial: RoutePaths.sosAlertFor('10', '501')),
      );
      await tester.pumpAndSettle();
      await _tap(tester, 'Acknowledge');
      await tester.pumpAndSettle();
      expect(_authStatus(tester), AuthSessionStatus.unauthenticated);
    });
  });
}
