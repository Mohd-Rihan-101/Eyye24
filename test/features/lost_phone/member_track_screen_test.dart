import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/core/utils/maps_launcher.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/family_contact/domain/contact_phone.dart';
import 'package:eyye24_app/features/family_contact/domain/family_contact.dart';
import 'package:eyye24_app/features/location/domain/location_tracking_status.dart';
import 'package:eyye24_app/features/location/domain/member_location.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_providers.dart';
import 'package:eyye24_app/features/lost_phone/presentation/screens/member_track_screen.dart';

import '../family/family_test_doubles.dart';
import 'member_track_test_doubles.dart';

// Made-up people, numbers and places only.

final _now = DateTime.utc(2026, 12, 22, 10);

late FakeMemberLocationRemote remote;
late List<Uri> opened;

FamilyContact _contact({
  String? userId = '11',
  List<String> circleIds = const ['10', '20'],
}) => FamilyContact(
  id: 'user-11',
  name: 'Member One',
  phone: ContactPhone.parse('+910000000011'),
  relationship: 'Son',
  circleName: 'Circle A',
  otherCircles: circleIds.length > 1 ? circleIds.length - 1 : 0,
  userId: userId,
  circleIds: circleIds,
);

MemberLocation _at(Duration age, {int? battery = 80, bool? isStale}) =>
    MemberLocation(
      userId: '11',
      latitude: 28.6139,
      longitude: 77.209,
      accuracy: 12,
      batteryLevel: battery,
      recordedAt: _now.subtract(age),
      isStale: isStale,
    );

List<Override> _overrides() => [
  ...familyTestOverrides(FakeFamilyRemoteDataSource()),
  locationRemoteDataSourceProvider.overrideWithValue(remote),
  mapsApiKeyConfiguredProvider.overrideWith((ref) async => false),
  locationClockProvider.overrideWithValue(() => _now),
  mapsLauncherProvider.overrideWithValue((uri) async {
    opened.add(uri);
    return true;
  }),
];

/// The Track screen on its own.
Future<void> _pump(WidgetTester tester, {FamilyContact? contact}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: _overrides(),
      child: MaterialApp(
        theme: AppTheme.light,
        home: MemberTrackScreen(contact: contact ?? _contact()),
      ),
    ),
  );
  await tester.pump(); // The first refresh starts.
  await tester.pump(); // ...and answers.
}

/// A Home stub that pushes Track, so it can be closed and covered.
Future<void> _pushFromHome(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: _overrides(),
      child: MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => Scaffold(
                body: TextButton(
                  onPressed: () => context.push('/track'),
                  child: const Text('OPEN TRACK'),
                ),
              ),
            ),
            GoRoute(
              path: '/track',
              builder: (context, state) =>
                  MemberTrackScreen(contact: _contact()),
            ),
            GoRoute(
              path: '/other',
              builder: (context, state) =>
                  const Scaffold(body: Text('OTHER SCREEN')),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.tap(find.text('OPEN TRACK'));
  await tester.pumpAndSettle();
}

Future<void> _setLifecycle(
  WidgetTester tester,
  List<AppLifecycleState> states,
) async {
  for (final state in states) {
    tester.binding.handleAppLifecycleStateChanged(state);
    await tester.pump();
  }
}

const _toBackground = [
  AppLifecycleState.inactive,
  AppLifecycleState.hidden,
  AppLifecycleState.paused,
];
const _toForeground = [
  AppLifecycleState.hidden,
  AppLifecycleState.inactive,
  AppLifecycleState.resumed,
];

void main() {
  setUp(() {
    remote = FakeMemberLocationRemote();
    opened = [];
  });

  testWidgets('Directions to the shown position, with its age', (tester) async {
    remote.locations['10'] = _at(const Duration(minutes: 2));
    await _pump(tester);
    await tester.pumpAndSettle();

    expect(find.text('Last seen 2 min ago'), findsOneWidget);
    await tester.ensureVisible(find.text('Directions'));
    await tester.tap(find.text('Directions'));
    await tester.pump();
    expect(opened, [directionsUri(28.6139, 77.209)]);
  });

  testWidgets("Directions to an old position, or one the server's status "
      'calls stale: they may have moved', (tester) async {
    remote.locations['10'] = _at(const Duration(minutes: 8));
    remote.statuses['10'] = const LocationTrackingStatus(isStale: true);
    await _pump(tester);
    await tester.pumpAndSettle();
    expect(
      find.text('Last seen 8 min ago. They may have moved since.'),
      findsOneWidget,
    );
  });

  testWidgets('no Directions without a location, with sharing off, or once '
      'sharing is turned off', (tester) async {
    remote.locations['10'] = null;
    await _pump(tester);
    await tester.pumpAndSettle();
    expect(find.text('No location yet'), findsOneWidget);
    expect(find.text('Directions'), findsNothing);

    remote.locations['10'] = _at(const Duration(minutes: 1));
    await tester.tap(find.byTooltip('Refresh location'));
    await tester.pumpAndSettle();
    expect(find.text('Directions'), findsOneWidget);

    remote.locations.clear();
    await tester.tap(find.byTooltip('Refresh location'));
    await tester.pumpAndSettle();
    expect(find.text('Location sharing is off'), findsOneWidget);
    expect(find.text('Directions'), findsNothing);
  });

  testWidgets('loading, then the live location with its details', (
    tester,
  ) async {
    remote.gate = Completer<void>();
    remote.locations['10'] = _at(const Duration(minutes: 2));
    await _pump(tester);

    expect(find.byType(CircularProgressIndicator), findsWidgets);
    expect(find.text('Battery 80%'), findsNothing);

    remote.gate!.complete();
    await tester.pumpAndSettle();

    expect(find.text('Member One'), findsOneWidget);
    expect(find.text('Son · Circle A +1 more'), findsOneWidget);
    expect(find.text('Updated 2 min ago'), findsOneWidget);
    expect(find.text('Last updated 2 min ago'), findsOneWidget);
    expect(find.text('Accuracy ±12 m'), findsOneWidget);
    expect(find.text('Battery 80%'), findsOneWidget);
    expect(find.textContaining('may be outdated'), findsNothing);
    expect(remote.locationCalls, [('10', '11')]);
  });

  testWidgets('without a Maps key: the position as text, no map', (
    tester,
  ) async {
    remote.locations['10'] = _at(const Duration(minutes: 1));
    await _pump(tester);
    await tester.pumpAndSettle();

    expect(find.byType(GoogleMap), findsNothing);
    expect(find.text('28.61390, 77.20900'), findsOneWidget);
    expect(find.text('The map is not set up in this build.'), findsOneWidget);
    // Re-center needs a real map to move.
    expect(find.byTooltip('Re-center'), findsNothing);
  });

  test('map height: half the screen, at least 280, at most 560', () {
    expect(memberTrackMapHeight(800), 400);
    expect(memberTrackMapHeight(400), 280);
    expect(memberTrackMapHeight(1600), 560);
  });

  testWidgets('the map area takes about half the screen', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    remote.locations['10'] = _at(const Duration(minutes: 1));
    await _pump(tester);
    await tester.pumpAndSettle();

    final area = find.byKey(const ValueKey('member-track-map'));
    expect(tester.getSize(area).height, 450);
  });

  testWidgets('stale: says so, with "Last updated"', (tester) async {
    remote.locations['10'] = _at(const Duration(minutes: 30));
    await _pump(tester);
    await tester.pumpAndSettle();

    expect(
      find.text('Location may be outdated. Last updated 30 min ago'),
      findsOneWidget,
    );
    expect(find.text('Location may be outdated'), findsOneWidget);
  });

  testWidgets("the server's stale flag wins over a recent time", (
    tester,
  ) async {
    remote.locations['10'] = _at(const Duration(minutes: 2));
    remote.statuses['10'] = const LocationTrackingStatus(isStale: true);
    await _pump(tester);
    await tester.pumpAndSettle();

    expect(find.textContaining('Location may be outdated.'), findsOneWidget);
  });

  testWidgets('sharing off in every circle: says so, never a location', (
    tester,
  ) async {
    await _pump(tester);
    await tester.pumpAndSettle();

    expect(find.text('Location sharing is off'), findsOneWidget);
    expect(find.textContaining('Member One is not sharing'), findsOneWidget);
    expect(find.textContaining('Accuracy'), findsNothing);
    expect(remote.locationCalls, [('10', '11'), ('20', '11')]);
  });

  testWidgets('shared in the second circle only: uses it, and asks it first '
      'next time', (tester) async {
    remote.locations['20'] = _at(const Duration(minutes: 1));
    await _pump(tester);
    await tester.pumpAndSettle();

    expect(find.text('Battery 80%'), findsOneWidget);
    expect(remote.locationCalls, [('10', '11'), ('20', '11')]);

    await tester.tap(find.byTooltip('Refresh location'));
    await tester.pumpAndSettle();
    expect(remote.locationCalls.last, ('20', '11'));
    expect(remote.locationCalls, hasLength(3));
  });

  testWidgets('sharing turned off while open: the location disappears', (
    tester,
  ) async {
    remote.locations['10'] = _at(const Duration(minutes: 1));
    await _pump(tester);
    await tester.pumpAndSettle();
    expect(find.text('Battery 80%'), findsOneWidget);

    remote.locations.clear();
    await tester.tap(find.byTooltip('Refresh location'));
    await tester.pumpAndSettle();

    expect(find.text('Location sharing is off'), findsOneWidget);
    expect(find.text('Battery 80%'), findsNothing);
    expect(find.textContaining('28.61390'), findsNothing);
  });

  testWidgets('no location yet', (tester) async {
    remote.locations['10'] = null;
    await _pump(tester);
    await tester.pumpAndSettle();

    expect(find.text('No location yet'), findsOneWidget);
    expect(find.textContaining('Accuracy'), findsNothing);
  });

  testWidgets('first load fails: error with Retry, which loads it', (
    tester,
  ) async {
    remote.locations['10'] = const NetworkException('offline');
    await _pump(tester);
    await tester.pumpAndSettle();

    expect(find.textContaining('You appear to be offline'), findsOneWidget);

    remote.locations['10'] = _at(const Duration(minutes: 1));
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Battery 80%'), findsOneWidget);
  });

  testWidgets('a server error shows the fixed text, never the server one', (
    tester,
  ) async {
    remote.locations['10'] = const ServerException('SQLSTATE secret');
    await _pump(tester);
    await tester.pumpAndSettle();

    expect(
      find.text("Could not load this member's location. Please try again."),
      findsOneWidget,
    );
    expect(find.textContaining('SQLSTATE'), findsNothing);
  });

  testWidgets('a failed refresh keeps the last location, with Retry', (
    tester,
  ) async {
    // Tall enough for the details below the map, the notice and Directions.
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    remote.locations['10'] = _at(const Duration(minutes: 1));
    await _pump(tester);
    await tester.pumpAndSettle();

    remote.locations['10'] = const NetworkException('offline');
    await tester.tap(find.byTooltip('Refresh location'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not refresh'), findsOneWidget);
    expect(find.text('Battery 80%'), findsOneWidget);

    remote.locations['10'] = _at(Duration.zero, battery: 79);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not refresh'), findsNothing);
    expect(find.text('Battery 79%'), findsOneWidget);
  });

  testWidgets('a 401 signs the user out', (tester) async {
    remote.locations['10'] = const UnauthorizedException(
      'Unauthenticated',
      statusCode: 401,
    );
    await _pump(tester);
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MemberTrackScreen)),
    );
    expect(container.read(authSessionProvider).user, isNull);
  });

  testWidgets('refreshes every 20 s, not in the background, and at once on '
      'return', (tester) async {
    remote.locations['10'] = _at(const Duration(minutes: 1));
    await _pump(tester);
    await tester.pumpAndSettle();
    expect(remote.locationCalls, hasLength(1));

    await tester.pump(memberTrackRefreshInterval);
    await tester.pump();
    expect(remote.locationCalls, hasLength(2));

    await _setLifecycle(tester, _toBackground);
    await tester.pump(memberTrackRefreshInterval * 3);
    expect(remote.locationCalls, hasLength(2));

    await _setLifecycle(tester, _toForeground);
    await tester.pump();
    expect(remote.locationCalls, hasLength(3));
  });

  testWidgets('paused while covered by another screen; stops once closed', (
    tester,
  ) async {
    remote.locations['10'] = _at(const Duration(minutes: 1));
    await _pushFromHome(tester);
    expect(remote.locationCalls, hasLength(1));

    final router = GoRouter.of(tester.element(find.byType(MemberTrackScreen)));
    unawaited(router.push('/other'));
    await tester.pumpAndSettle();
    expect(find.text('OTHER SCREEN'), findsOneWidget);
    await tester.pump(memberTrackRefreshInterval * 2);
    expect(remote.locationCalls, hasLength(1));

    // Shown again: refreshes at once.
    router.pop();
    await tester.pumpAndSettle();
    expect(remote.locationCalls, hasLength(2));

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('OPEN TRACK'), findsOneWidget);
    await tester.pump(memberTrackRefreshInterval * 3);
    expect(remote.locationCalls, hasLength(2));
  });

  testWidgets('no member (restored route) or no account ID: not available, '
      'nothing fetched', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides(),
        child: MaterialApp(
          theme: AppTheme.light,
          home: const MemberTrackScreen(contact: null),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Location not available'), findsOneWidget);

    await _pump(tester, contact: _contact(userId: null));
    expect(find.text('Location not available'), findsOneWidget);
    await tester.pump(memberTrackRefreshInterval);
    expect(remote.locationCalls, isEmpty);
  });

  testWidgets('small screen does not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    remote.locations['10'] = _at(const Duration(minutes: 30));
    await _pump(tester);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
