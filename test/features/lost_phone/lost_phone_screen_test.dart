import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/core/widgets/app_card.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/family_contact/domain/family_contact.dart';
import 'package:eyye24_app/features/location/domain/member_location.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_providers.dart';
import 'package:eyye24_app/features/lost_phone/presentation/screens/lost_phone_screen.dart';
import 'package:eyye24_app/features/lost_phone/presentation/screens/member_track_screen.dart';

import '../family/family_test_doubles.dart';
import 'member_track_test_doubles.dart';

// Made-up people and numbers only.

late FakeFamilyRemoteDataSource family;
late FakeMemberLocationRemote locations;

/// The signed-in user's own row (account 1, see [AuthenticatedSession]).
const _me = FamilyMember(
  id: '1',
  userId: '1',
  displayName: 'Test User',
  mobileNumber: '+910000000001',
  status: 'active',
);

FamilyMember _member(
  String userId,
  String name, {
  String relationship = 'son',
  String status = 'active',
}) => FamilyMember(
  id: 'm$userId',
  userId: userId,
  displayName: name,
  mobileNumber: '+9100000000$userId',
  relationship: relationship,
  status: status,
);

Widget _app() => ProviderScope(
  overrides: [
    ...familyTestOverrides(family),
    locationRemoteDataSourceProvider.overrideWithValue(locations),
    mapsApiKeyConfiguredProvider.overrideWith((ref) async => false),
  ],
  child: MaterialApp.router(
    theme: AppTheme.light,
    routerConfig: GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => context.push(RoutePaths.lostPhone),
              child: const Text('OPEN LOST PHONE'),
            ),
          ),
        ),
        // The app's own route shape: Track is a child of Lost Phone.
        GoRoute(
          path: RoutePaths.lostPhone,
          builder: (context, state) => const LostPhoneScreen(),
          routes: [
            GoRoute(
              path: 'track',
              builder: (context, state) =>
                  MemberTrackScreen(contact: state.extra as FamilyContact?),
            ),
          ],
        ),
        GoRoute(
          path: RoutePaths.safeCircle,
          builder: (context, state) =>
              const Scaffold(body: Text('SAFE CIRCLE STUB')),
        ),
      ],
    ),
  ),
);

Future<void> _open(WidgetTester tester) async {
  await tester.pumpWidget(_app());
  await tester.pumpAndSettle();
  await tester.tap(find.text('OPEN LOST PHONE'));
  await tester.pumpAndSettle();
}

Finder _trackButton(String name) => find.descendant(
  of: find.ancestor(of: find.text(name), matching: find.byType(AppCard)).first,
  matching: find.text('Track'),
);

void main() {
  setUp(() {
    family =
        FakeFamilyRemoteDataSource(const [
            FamilyGroup(id: '10', name: 'Circle A'),
            FamilyGroup(id: '20', name: 'Circle B'),
          ])
          ..membersByFamily['10'] = [
            _me,
            _member('12', 'Member Two'),
            _member('11', 'Member One'),
            _member('13', 'Invited Member', status: 'pending'),
          ]
          ..membersByFamily['20'] = [
            _me,
            _member('11', 'Member One', relationship: 'other'),
          ];
    locations = FakeMemberLocationRemote();
  });

  testWidgets('lists the circle members once each, by name, with Track', (
    tester,
  ) async {
    await _open(tester);

    expect(find.text('Lost Phone'), findsOneWidget);
    expect(find.text('Family members'), findsOneWidget);
    expect(find.text('Member One'), findsOneWidget);
    expect(find.text('Son · Circle A +1 more'), findsOneWidget);
    expect(find.text('Member Two'), findsOneWidget);
    expect(find.text('Son · Circle A'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Member One')).dy,
      lessThan(tester.getTopLeft(find.text('Member Two')).dy),
    );
    // Never the user, never someone who hasn't joined.
    expect(find.text('Test User'), findsNothing);
    expect(find.text('Invited Member'), findsNothing);
    expect(find.text('Track'), findsNWidgets(2));
    expect(find.text('Call'), findsNothing);
    // Nothing is fetched until Track is tapped.
    expect(locations.locationCalls, isEmpty);
  });

  testWidgets('the sample devices, preview banner and fake buttons are gone', (
    tester,
  ) async {
    await _open(tester);
    for (final text in [
      'My Phone',
      'Family Tablet',
      'Spare Phone',
      'Preview',
      'sample',
      'Track Location',
      'Ring Phone',
      'Choose a device',
    ]) {
      expect(find.textContaining(text), findsNothing, reason: text);
    }
  });

  testWidgets('Track opens that member\'s live location', (tester) async {
    locations.locations['10'] = MemberLocation(
      userId: '11',
      latitude: 28.6139,
      longitude: 77.209,
      accuracy: 12,
      recordedAt: DateTime.now(),
    );
    await _open(tester);

    await tester.tap(_trackButton('Member One'));
    await tester.pumpAndSettle();

    expect(find.byType(MemberTrackScreen), findsOneWidget);
    expect(find.text('Member One'), findsOneWidget); // The title.
    expect(find.text('Accuracy ±12 m'), findsOneWidget);
    expect(locations.locationCalls.first, ('10', '11'));

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Family members'), findsOneWidget);
  });

  testWidgets('a member without an account ID cannot be tracked', (
    tester,
  ) async {
    family.membersByFamily['20'] = [
      _me,
      const FamilyMember(
        id: 'm99',
        displayName: 'No Account',
        mobileNumber: '+910000000099',
        status: 'active',
      ),
    ];
    await _open(tester);

    expect(find.text('No Account'), findsOneWidget);
    expect(find.text('Location not available'), findsOneWidget);
    expect(find.text('Track'), findsNWidgets(2)); // The other two only.
  });

  testWidgets('no members yet: the empty state links to Safe Circle', (
    tester,
  ) async {
    family = FakeFamilyRemoteDataSource();
    await _open(tester);

    expect(find.text('No family members yet'), findsOneWidget);
    await tester.tap(find.text('Go to Safe Circle'));
    await tester.pumpAndSettle();
    expect(find.text('SAFE CIRCLE STUB'), findsOneWidget);
  });

  testWidgets('a failed load shows Retry, which loads the members', (
    tester,
  ) async {
    var fail = true;
    family.fetchMembersImpl = (id) async {
      if (fail) throw const NetworkException('offline');
      return family.membersByFamily[id] ?? [];
    };
    await _open(tester);

    expect(find.textContaining('You appear to be offline'), findsOneWidget);
    expect(find.text('Track'), findsNothing);

    fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Member One'), findsOneWidget);
  });

  testWidgets('one circle failing keeps the others, with a notice', (
    tester,
  ) async {
    family.fetchMembersImpl = (id) async {
      if (id == '20') throw const ServerException('boom', statusCode: 500);
      return family.membersByFamily[id] ?? [];
    };
    await _open(tester);

    expect(find.text('Some family members could not be loaded.'), findsOne);
    expect(find.text('Member One'), findsOneWidget);
    expect(find.text('Son · Circle A'), findsNWidgets(2));
  });

  testWidgets('small screen does not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _open(tester);
    expect(tester.takeException(), isNull);
  });
}
