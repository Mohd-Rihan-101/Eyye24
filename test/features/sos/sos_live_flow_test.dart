import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/sos/domain/sos_alert.dart';
import 'package:eyye24_app/features/sos/presentation/providers/own_active_sos_controller.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';
import 'package:eyye24_app/features/sos/presentation/screens/sos_alert_screen.dart';
import 'package:eyye24_app/features/sos/presentation/screens/sos_live_screen.dart';

import 'package:eyye24_app/features/location/presentation/providers/location_providers.dart';

import '../../support/demo_test_doubles.dart';
import '../family/family_test_doubles.dart';
import '../location/location_test_doubles.dart';
import 'sos_test_doubles.dart';

// The real SOS flow, against a FAKE SosRemoteDataSource. No HTTP: the shared
// API client is also routed through a RecordingInterceptor that blocks and
// records any request, and every test asserts it saw none.

late FakeFamilyRemoteDataSource families;
late FakeSosRemoteDataSource sos;
late RecordingInterceptor api;

Widget _app({
  bool flag = true,
  bool fakeRemote = true,
  String initial = '/',
}) => ProviderScope(
  overrides: [
    ...familyTestOverrides(families),
    localStoreProvider.overrideWithValue(FakeLocalStore()),
    recordApiCalls(api),
    sosApiEnabledProvider.overrideWithValue(flag),
    if (fakeRemote) sosRemoteDataSourceProvider.overrideWithValue(flag ? sos : null),
    sosLocationRemoteDataSourceProvider.overrideWithValue(
      FakeSosLocationRemoteDataSource(),
    ),
    // No platform location plugin in tests: granted, but no fix.
    deviceLocationServiceProvider.overrideWithValue(FakeDeviceLocationService()),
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
          path: RoutePaths.familyCreate,
          builder: (context, state) => const Text('CREATE FORM'),
        ),
        GoRoute(
          path: RoutePaths.familyInvite,
          builder: (context, state) => Text('INVITE ${state.extra}'),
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

Future<void> _open(WidgetTester tester, {bool flag = true}) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(flag: flag));
  await tester.pumpAndSettle();
  await tester.tap(find.text('OPEN SOS'));
  await tester.pumpAndSettle();
}

// CHANGED 2026-12-20 (one-tap SOS): no Review / Send SOS Alert steps; the
// countdown starts when /sos opens.
/// The full countdown → result.
Future<void> _sendThroughCountdown(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

Future<void> _openAlert(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(initial: RoutePaths.sosAlertFor('10', '501')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    families = FakeFamilyRemoteDataSource([
      const FamilyGroup(id: '10', name: 'The Smiths', typeValue: 'home'),
    ]);
    sos = FakeSosRemoteDataSource();
    api = RecordingInterceptor();
  });

  tearDown(() => expect(api.requests, isEmpty));

  group('/sos route', () {
    testWidgets('flag off: the local demo, unchanged', (tester) async {
      await _open(tester, flag: false);
      expect(find.text('What is the emergency?'), findsOneWidget);
      expect(find.textContaining('does not send an alert'), findsOneWidget);
      expect(find.textContaining('REAL alert'), findsNothing);
      // Tests run as a debug build: the notice says why it is the demo.
      expect(
        find.textContaining('compiled without EYYE24_SOS_API=true'),
        findsOneWidget,
      );
    });

    // CHANGED 2026-12-20 (one-tap SOS): the real flow has no compose step;
    // its countdown screen (with the fixed explanation) opens at once.
    testWidgets('flag on: the real flow, clearly labelled', (tester) async {
      await _open(tester);
      expect(find.byKey(const ValueKey('sos-countdown')), findsOneWidget);
      expect(
        find.text(
          'Your Safe Circle will be alerted. This does not contact '
          'emergency services.',
        ),
        findsOneWidget,
      );
      expect(find.text('What is the emergency?'), findsNothing);
      expect(find.textContaining('Demo mode'), findsNothing);
      expect(find.textContaining('EYYE24_SOS_API'), findsNothing);
      await _tap(tester, 'Cancel');
      await tester.pumpAndSettle();
    });

    testWidgets('flag on: stays on the real flow after rebuilds, never '
        'dropping back to the demo', (tester) async {
      await _open(tester);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('SOS alert sent'), findsOneWidget);
      expect(find.textContaining('Demo mode'), findsNothing);
    });
  });

  // NEW 2026-12-20 (one-tap SOS, docs/ONE_TAP_SOS_AND_SINGLE_CIRCLE.md):
  // replaces the compose → review → Send SOS Alert tests.
  group('one-tap sending (fake API)', () {
    testWidgets('the Home tap is the only action: a 3-second countdown, then '
        'ONE alert with the default message, and the sent screen', (
      tester,
    ) async {
      await _open(tester);
      expect(find.text('3'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('2'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(sos.triggers, isEmpty, reason: 'nothing before the countdown ends');

      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(sos.triggers, [(familyId: '10', message: 'Need emergency help')]);
      expect(find.text('SOS alert sent'), findsOneWidget);
      expect(find.textContaining('not guaranteed'), findsOneWidget);
      expect(find.text('View Alert'), findsOneWidget);

      // Nothing more is ever sent by itself.
      await tester.pump(const Duration(seconds: 10));
      expect(sos.triggers, hasLength(1));
    });

    testWidgets('Cancel during the countdown sends nothing and returns Home',
        (tester) async {
      await _open(tester);
      await tester.pump(const Duration(seconds: 1));
      await _tap(tester, 'Cancel');
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));

      expect(sos.triggers, isEmpty);
      expect(find.text('OPEN SOS'), findsOneWidget);
      expect(find.text('Cancelled. Nothing was sent.'), findsOneWidget);
    });

    testWidgets('Back during the countdown cancels: nothing is sent',
        (tester) async {
      await _open(tester);
      await tester.pump(const Duration(seconds: 1));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));

      expect(sos.triggers, isEmpty);
      expect(find.text('OPEN SOS'), findsOneWidget);
    });

    testWidgets('a double tap on the Home card opens one countdown and sends '
        'ONE alert', (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      await tester.tap(find.text('OPEN SOS'));
      await tester.tap(find.text('OPEN SOS'), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      expect(sos.triggers, hasLength(1));
      expect(find.text('SOS alert sent'), findsOneWidget);
      expect(find.byType(SosLiveScreen), findsOneWidget);
      await _tap(tester, 'Done');
      await tester.pumpAndSettle();
      expect(find.text('OPEN SOS'), findsOneWidget, reason: 'one screen only');
      expect(sos.triggers, hasLength(1));
    });

    testWidgets('Back while sending does not leave or send again; app '
        'resume after the send sends nothing', (tester) async {
      final pending = Completer<void>();
      sos.triggerImpl = (familyId) async {
        await pending.future;
        return sosTestAlert(familyId: familyId);
      };
      await _open(tester);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Sending…'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Sending…'), findsOneWidget);

      pending.complete();
      await tester.pumpAndSettle();
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(sos.triggers, hasLength(1));
      expect(find.text('SOS alert sent'), findsOneWidget);
    });

    testWidgets('the confirmed alert is remembered for the sender (Home '
        'banner and bell)', (tester) async {
      await _open(tester);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold).first),
      );
      final own = container.read(ownActiveSosProvider);
      expect(own.single.record.key, (familyId: '10', sosId: '501'));
      expect(own.single.record.circleName, 'The Smiths');
    });

    testWidgets('no Safe Circle: nothing is sent; "Create your Safe Circle '
        'first" opens the create form', (tester) async {
      families = FakeFamilyRemoteDataSource();
      await _open(tester);
      expect(find.text('Create your Safe Circle first'), findsOneWidget);
      expect(find.byKey(const ValueKey('sos-countdown')), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      expect(sos.triggers, isEmpty);

      await _tap(tester, 'Create Safe Circle');
      await tester.pumpAndSettle();
      expect(find.text('CREATE FORM'), findsOneWidget);
    });

    testWidgets('only member of the circle: nothing is sent; "Add a family '
        'member first" opens the invite screen for that circle', (
      tester,
    ) async {
      families = FakeFamilyRemoteDataSource([
        const FamilyGroup(
          id: '10',
          name: 'The Smiths',
          isOwner: true,
          membersCount: 1,
        ),
      ]);
      await _open(tester);
      expect(
        find.text(
          'Add a family member first so someone can receive your alert',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Nobody was alerted'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(sos.triggers, isEmpty);

      await _tap(tester, 'Invite a Family Member');
      await tester.pumpAndSettle();
      expect(find.text('INVITE 10'), findsOneWidget);
    });

    testWidgets('the circle list cannot be loaded: nothing is sent, and it '
        'says so', (tester) async {
      families.fetchFamiliesImpl = () async =>
          throw const NetworkException('offline');
      await _open(tester);
      expect(find.text('Your alert was not sent'), findsOneWidget);
      expect(find.textContaining('could not load your Safe Circle'), findsOne);
      await tester.pump(const Duration(seconds: 5));
      expect(sos.triggers, isEmpty);
    });

    testWidgets('several circles: one request per circle, a circle where the '
        'user is alone is skipped and named', (tester) async {
      families = FakeFamilyRemoteDataSource([
        const FamilyGroup(id: '10', name: 'The Smiths', membersCount: 3),
        const FamilyGroup(id: '11', name: 'Solo Circle', membersCount: 1),
        const FamilyGroup(id: '12', name: 'Grandparents'),
      ]);
      sos.triggerImpl = (familyId) async =>
          sosTestAlert(familyId: familyId, sosId: '50$familyId');
      await _open(tester);
      expect(find.textContaining('Your 2 Safe Circles'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(
        sos.triggers.map((t) => t.familyId).toList()..sort(),
        ['10', '12'],
      );
      expect(find.text('SOS alert sent'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('sos-circle-result-10')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sos-circle-result-12')),
        findsOneWidget,
      );
      expect(find.textContaining('Not sent to Solo Circle'), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold).first),
      );
      expect(container.read(ownActiveSosProvider), hasLength(2));
    });

    testWidgets('partial failure is shown honestly; Retry sends ONLY the '
        'failed circle, once', (tester) async {
      families = FakeFamilyRemoteDataSource([
        const FamilyGroup(id: '10', name: 'The Smiths'),
        const FamilyGroup(id: '12', name: 'Grandparents'),
      ]);
      var failNext = true;
      sos.triggerImpl = (familyId) async {
        if (familyId == '12' && failNext) {
          failNext = false;
          throw const NetworkException('raw');
        }
        return sosTestAlert(familyId: familyId, sosId: '50$familyId');
      };
      await _open(tester);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(find.text('Sent to 1 of 2 Safe Circles'), findsOneWidget);
      expect(find.text("You're offline. Your alert was not sent"), findsOne);
      expect(find.text('SOS alert sent'), findsNothing);
      await tester.pump(const Duration(seconds: 10));
      expect(sos.triggers, hasLength(2), reason: 'never resent by itself');

      await _tap(tester, 'Retry Grandparents');
      await tester.pumpAndSettle();
      expect(sos.triggers.map((t) => t.familyId).toList(), [
        '10',
        '12',
        '12',
      ]);
      expect(find.text('SOS alert sent'), findsOneWidget);
    });

    testWidgets('a refused request (422) says it was NOT sent in fixed app '
        'text; nothing is resent by itself; Send Again sends once, at once',
        (tester) async {
      var calls = 0;
      sos.triggerImpl = (familyId) async {
        if (calls++ == 0) {
          throw const ValidationException('The latitude field is invalid.');
        }
        return sosTestAlert(familyId: familyId);
      };
      await _open(tester);
      await _sendThroughCountdown(tester);

      expect(find.text('Your alert was not sent'), findsOneWidget);
      expect(find.textContaining('The server refused this alert'), findsOneWidget);
      expect(find.text('The latitude field is invalid.'), findsNothing);
      await tester.pump(const Duration(seconds: 10));
      expect(sos.triggers, hasLength(1), reason: 'never resent by itself');

      await _tap(tester, 'Send Again');
      await tester.pumpAndSettle();
      expect(sos.triggers, hasLength(2));
      expect(find.text('SOS alert sent'), findsOneWidget);
    });

    for (final error in <Object>[
      const RequestTimeoutException('Timed out.'),
      const ServerException('Server Error', statusCode: 500),
      const ServerException('The server returned an unexpected response.'),
    ]) {
      testWidgets('$error says the alert MAY have been sent', (tester) async {
        sos.triggerImpl = (_) async => throw error;
        await _open(tester);
        await _sendThroughCountdown(tester);
        expect(find.text('Your alert may not have been sent'), findsOneWidget);
        expect(
          find.textContaining('alert your Safe Circle twice'),
          findsOneWidget,
        );
        expect(sos.triggers, hasLength(1));
      });
    }

    testWidgets('View Alert opens the alert loaded from the server',
        (tester) async {
      await _open(tester);
      await _sendThroughCountdown(tester);
      await _tap(tester, 'View Alert');
      await tester.pumpAndSettle();

      expect(sos.detailCalls, ['501']);
      expect(find.text('SOS Alert'), findsOneWidget);
      expect(find.text('This SOS is active.'), findsOneWidget);
      expect(find.text("I'm Safe — Resolve"), findsOneWidget);
    });
  });

  group('alert screen (fake API)', () {
    testWidgets('raised by me: no Acknowledge; Resolve sends the note and '
        'shows resolved', (tester) async {
      sos.detailsAfterResolve = sosTestAlert(status: SosStatus.resolved);
      await _openAlert(tester);

      expect(find.text('You'), findsOneWidget);
      expect(find.text('The Smiths'), findsOneWidget);
      expect(find.text('Need help'), findsOneWidget);
      expect(find.text('Not shared'), findsOneWidget);
      expect(find.text('Acknowledge'), findsNothing);

      await _tap(tester, "I'm Safe — Resolve");
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'All fine now');
      await tester.tap(find.text('Resolve'));
      await tester.pumpAndSettle();

      expect(sos.resolveCalls, [(sosId: '501', note: 'All fine now')]);
      expect(find.text('This SOS has been resolved.'), findsOneWidget);
      expect(find.text("I'm Safe — Resolve"), findsNothing);
    });

    testWidgets('cancelling the resolve dialog sends nothing', (tester) async {
      await _openAlert(tester);
      await _tap(tester, "I'm Safe — Resolve");
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(sos.resolveCalls, isEmpty);
      expect(find.text('This SOS is active.'), findsOneWidget);
    });

    testWidgets('raised by another member: Acknowledge, and no Resolve for '
        'an ordinary member', (tester) async {
      sos.details = sosTestAlert(triggeredBy: '7');
      await _openAlert(tester);

      expect(find.text('A member of this Safe Circle'), findsOneWidget);
      expect(find.text('Mark as Resolved'), findsNothing);

      await _tap(tester, 'Acknowledge');
      await tester.pumpAndSettle();

      expect(sos.acknowledgeCalls, ['501']);
      expect(find.text('You acknowledged this alert.'), findsOneWidget);
      expect(find.text('Acknowledge'), findsNothing);
    });

    testWidgets('acknowledging refreshes the alert from the server and does '
        'not mark it resolved', (tester) async {
      sos.details = sosTestAlert(triggeredBy: '7');
      await _openAlert(tester);

      await _tap(tester, 'Acknowledge');
      await tester.pumpAndSettle();

      expect(sos.detailCalls, ['501', '501']);
      expect(sos.alertFamilyIds, ['10', '10', '10']);
      expect(find.text('This SOS is active.'), findsOneWidget);
      expect(find.text('You acknowledged this alert.'), findsOneWidget);
    });

    testWidgets('a double tap on Acknowledge sends one request',
        (tester) async {
      sos.details = sosTestAlert(triggeredBy: '7');
      await _openAlert(tester);

      await tester.tap(find.text('Acknowledge'));
      await tester.tap(find.text('Acknowledge'));
      await tester.pumpAndSettle();

      expect(sos.acknowledgeCalls, ['501']);
    });

    testWidgets('resolving refreshes the alert and shows the server\'s '
        'resolved time', (tester) async {
      sos.detailsAfterResolve = sosTestAlert(
        status: SosStatus.resolved,
        resolvedAt: DateTime.utc(2026, 10, 20, 10),
      );
      await _openAlert(tester);
      expect(find.text('RESOLVED'), findsNothing);

      await _tap(tester, "I'm Safe — Resolve");
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resolve'));
      await tester.pumpAndSettle();

      expect(sos.detailCalls, ['501', '501']);
      expect(sos.alertFamilyIds, ['10', '10', '10']);
      expect(find.text('This SOS has been resolved.'), findsOneWidget);
      expect(find.text('RESOLVED'), findsOneWidget);
    });

    testWidgets('a failed refresh after resolving keeps the confirmed '
        'resolved state', (tester) async {
      await _openAlert(tester);
      sos.detailsError = const NetworkException('No connection.');

      await _tap(tester, "I'm Safe — Resolve");
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resolve'));
      await tester.pumpAndSettle();

      expect(sos.resolveCalls, hasLength(1));
      expect(find.text('This SOS has been resolved.'), findsOneWidget);
      expect(find.text('No connection.'), findsNothing);
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('resolving an alert another member already resolved (409) '
        'shows the reason and reloads it', (tester) async {
      sos.resolveError = const ServerException(
        'SOS is already resolved.',
        statusCode: 409,
      );
      await _openAlert(tester);
      sos.details = sosTestAlert(status: SosStatus.resolved);

      await _tap(tester, "I'm Safe — Resolve");
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resolve'));
      await tester.pumpAndSettle();

      // Changed in Phase 2: fixed app text, never the backend's message.
      expect(find.text('This SOS alert is no longer active.'), findsOneWidget);
      expect(find.text('SOS is already resolved.'), findsNothing);
      expect(sos.detailCalls, hasLength(2));
      expect(find.text('This SOS has been resolved.'), findsOneWidget);
    });

    testWidgets('the owner may resolve another member\'s alert', (tester) async {
      families = FakeFamilyRemoteDataSource([
        const FamilyGroup(id: '10', name: 'The Smiths', isOwner: true),
      ]);
      sos.details = sosTestAlert(triggeredBy: '7');
      await _openAlert(tester);

      await _tap(tester, 'Mark as Resolved');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resolve'));
      await tester.pumpAndSettle();
      expect(sos.resolveCalls, [(sosId: '501', note: null)]);
    });

    testWidgets('acknowledging an alert that is no longer active (409) shows '
        'the reason and reloads it', (tester) async {
      sos.details = sosTestAlert(triggeredBy: '7');
      sos.acknowledgeError = const ServerException(
        'SOS is no longer active.',
        statusCode: 409,
      );
      await _openAlert(tester);
      sos.details = sosTestAlert(triggeredBy: '7', status: SosStatus.resolved);

      await _tap(tester, 'Acknowledge');
      await tester.pumpAndSettle();

      // Changed in Phase 2: fixed app text, never the backend's message.
      expect(find.text('This SOS alert is no longer active.'), findsOneWidget);
      expect(find.text('SOS is no longer active.'), findsNothing);
      expect(sos.detailCalls, hasLength(2));
      expect(find.text('This SOS has been resolved.'), findsOneWidget);
      expect(find.text('Acknowledge'), findsNothing);
    });

    testWidgets('a refused resolve (403) keeps the alert active and shows the '
        'reason', (tester) async {
      sos.resolveError = const UnauthorizedException(
        'This action is unauthorized.',
        statusCode: 403,
      );
      await _openAlert(tester);
      await _tap(tester, "I'm Safe — Resolve");
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resolve'));
      await tester.pumpAndSettle();

      // Changed in Phase 2: fixed app text, never the backend's message.
      expect(
        find.text("You don't have permission to do this for this Safe Circle."),
        findsOneWidget,
      );
      expect(find.text('This action is unauthorized.'), findsNothing);
      expect(find.text('This SOS is active.'), findsOneWidget);
    });

    testWidgets('a resolved alert offers no action', (tester) async {
      sos.details = sosTestAlert(triggeredBy: '7', status: SosStatus.resolved);
      await _openAlert(tester);
      expect(find.text('This SOS has been resolved.'), findsOneWidget);
      expect(find.text('Acknowledge'), findsNothing);
      expect(find.text('Mark as Resolved'), findsNothing);
    });

    testWidgets('flag off: the alert screen calls nothing and says SOS is '
        'unavailable', (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          flag: false,
          fakeRemote: false,
          initial: RoutePaths.sosAlertFor('10', '501'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SOS alerts are not available in this build.'), findsOneWidget);
      expect(sos.detailCalls, isEmpty);
    });
  });
}
