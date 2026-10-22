import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/family/presentation/screens/family_dashboard_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/invite_member_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/safe_circle_screen.dart';

import 'family_member_test.dart' show brotherJson, ownerJson;
import 'family_test_doubles.dart';

final _owner = FamilyMember.fromJson(ownerJson);
final _brother = FamilyMember.fromJson(brotherJson);

late FakeFamilyRemoteDataSource remote;

Widget _app() => ProviderScope(
  overrides: familyTestOverrides(remote),
  child: MaterialApp.router(
    theme: AppTheme.light,
    routerConfig: GoRouter(
      initialLocation: RoutePaths.safeCircle,
      routes: [
        GoRoute(
          path: RoutePaths.safeCircle,
          builder: (context, state) => const SafeCircleScreen(),
        ),
        GoRoute(
          path: RoutePaths.familyDashboard,
          builder: (context, state) =>
              FamilyDashboardScreen(familyId: state.extra as String?),
        ),
        GoRoute(
          path: RoutePaths.familyInvite,
          builder: (context, state) => const InviteMemberScreen(),
        ),
        GoRoute(
          path: RoutePaths.familyMemberDetail,
          builder: (context, state) =>
              memberDetailFromExtra(state.extra),
        ),
      ],
    ),
  ),
);

/// Opens the dashboard of the family with [id] from the Safe Circle list.
Future<void> _openFamily(
  WidgetTester tester,
  String id, {
  bool settle = true,
}) async {
  await tester.tap(find.byKey(ValueKey(id)));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    // Finish the page transition without waiting on the members request.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }
}

Future<void> _start(WidgetTester tester) async {
  await tester.pumpWidget(_app());
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    remote = FakeFamilyRemoteDataSource(const [
      FamilyGroup(
        id: '10',
        name: 'Rihan Family Updated',
        typeValue: 'home',
        membersCount: 2,
      ),
      FamilyGroup(id: '12', name: 'Chauhan Family', typeValue: 'villa'),
    ]);
  });

  testWidgets('lists the members returned for the opened family, with '
      'relationship, permission and Owner only where the API says so', (
    tester,
  ) async {
    remote.membersByFamily['10'] = [_owner, _brother];
    await _start(tester);
    await _openFamily(tester, '10');

    // Fetched for this family's real ID.
    expect(remote.fetchMembersCalls, ['10']);
    expect(find.text('Member list not available yet'), findsNothing);

    // Header kept: name, type, backend member count.
    expect(find.text('Rihan Family Updated'), findsWidgets);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('2 members'), findsOneWidget);

    final owner = find.byKey(const ValueKey('10'));
    final brother = find.byKey(const ValueKey('11'));
    Finder inRow(Finder row, String text) =>
        find.descendant(of: row, matching: find.text(text));

    expect(inRow(owner, 'Mohd Rihan'), findsOneWidget);
    expect(inRow(owner, 'Other'), findsOneWidget);
    expect(inRow(owner, 'Admin'), findsOneWidget);
    expect(inRow(owner, 'Owner'), findsOneWidget);

    expect(inRow(brother, 'Rihan'), findsOneWidget);
    expect(inRow(brother, 'Brother'), findsOneWidget);
    expect(inRow(brother, 'View'), findsOneWidget);
    expect(inRow(brother, 'Owner'), findsNothing);

    // Null photos fall back to an initial; nothing is fetched or invented.
    expect(find.byType(Image), findsNothing);
    expect(inRow(owner, 'M'), findsOneWidget);
    expect(inRow(brother, 'R'), findsOneWidget);

    // "active" is the normal case and isn't labelled; no phone numbers.
    expect(find.text('Active'), findsNothing);
    expect(find.textContaining('+91'), findsNothing);

    // Existing controls are still there.
    expect(find.text('+ Add Member'), findsOneWidget);
    expect(find.text('Leave Group'), findsOneWidget);
  });

  testWidgets('shows a loader — not the empty state — while members load', (
    tester,
  ) async {
    final gate = Completer<List<FamilyMember>>();
    remote.fetchMembersImpl = (_) => gate.future;
    await _start(tester);
    await _openFamily(tester, '10', settle: false);

    expect(find.bySemanticsLabel('Loading members'), findsOneWidget);
    expect(find.text('No members yet'), findsNothing);
    expect(find.text('+ Add Member'), findsOneWidget);
    expect(find.text('Leave Group'), findsOneWidget);

    gate.complete([_brother]);
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Loading members'), findsNothing);
    expect(find.text('Rihan'), findsOneWidget);
  });

  testWidgets('a family with no members shows the empty state', (tester) async {
    await _start(tester);
    await _openFamily(tester, '12');

    expect(remote.fetchMembersCalls, ['12']);
    expect(find.text('No members yet'), findsOneWidget);
    expect(find.text('+ Add Member'), findsOneWidget);
    expect(find.text('Leave Group'), findsOneWidget);
  });

  testWidgets('a failed request shows an error with Retry — not the empty '
      'state, not auto-retried — and Retry loads the members', (tester) async {
    remote.fetchMembersImpl = (_) async =>
        throw const NetworkException('SocketException: errno = 7');
    await _start(tester);
    await _openFamily(tester, '10');
    await tester.pump(const Duration(seconds: 30));

    expect(find.textContaining('Unable to connect'), findsOneWidget);
    expect(find.textContaining('SocketException'), findsNothing);
    expect(find.text('No members yet'), findsNothing);
    expect(find.text('Mohd Rihan'), findsNothing);
    expect(remote.fetchMembersCalls, ['10']);
    expect(find.text('+ Add Member'), findsOneWidget);
    expect(find.text('Leave Group'), findsOneWidget);

    remote
      ..fetchMembersImpl = null
      ..membersByFamily['10'] = [_owner, _brother];
    await tester.ensureVisible(find.text('Retry'));
    await tester.pump();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(remote.fetchMembersCalls, ['10', '10']);
    expect(find.text('Retry'), findsNothing);
    expect(find.text('Mohd Rihan'), findsOneWidget);
    expect(find.text('Rihan'), findsOneWidget);
  });

  testWidgets('a 403 shows the backend message', (tester) async {
    remote.fetchMembersImpl = (_) async => throw const UnauthorizedException(
      'You are not a member of this family.',
      statusCode: 403,
    );
    await _start(tester);
    await _openFamily(tester, '10');

    expect(find.text('You are not a member of this family.'), findsOneWidget);
  });

  testWidgets('a 401 clears the session through the existing handler', (
    tester,
  ) async {
    remote.fetchMembersImpl = (_) async =>
        throw const UnauthorizedException('Unauthenticated.', statusCode: 401);
    await _start(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SafeCircleScreen)),
    );
    // Not pumpAndSettle: once signed out the screens show loaders until the
    // app's router (not part of this test) redirects to Login.
    await _openFamily(tester, '10', settle: false);

    expect(
      container.read(authSessionProvider).status,
      AuthSessionStatus.unauthenticated,
    );
    expect(remote.fetchMembersCalls, ['10']);
    expect(find.text('Mohd Rihan'), findsNothing);
  });

  testWidgets('opening another family never shows the previous family\'s '
      'members', (tester) async {
    remote.membersByFamily['10'] = [_owner, _brother];
    await _start(tester);
    await _openFamily(tester, '10');
    expect(find.text('Mohd Rihan'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    final gate = Completer<List<FamilyMember>>();
    remote.fetchMembersImpl = (_) => gate.future;
    await _openFamily(tester, '12', settle: false);

    // Family 12 is still loading: family 10's members must not be visible.
    expect(remote.fetchMembersCalls, ['10', '12']);
    expect(find.bySemanticsLabel('Loading members'), findsOneWidget);
    expect(find.text('Mohd Rihan'), findsNothing);
    expect(find.text('Rihan'), findsNothing);

    gate.complete(const [
      FamilyMember(id: '40', userId: '50', displayName: 'Asha Chauhan'),
    ]);
    await tester.pumpAndSettle();

    expect(find.text('Asha Chauhan'), findsOneWidget);
    expect(find.text('Mohd Rihan'), findsNothing);
  });

  testWidgets('reopening a family fetches its members again', (tester) async {
    remote.membersByFamily['10'] = [_owner];
    await _start(tester);
    await _openFamily(tester, '10');
    await tester.pageBack();
    await tester.pumpAndSettle();

    remote.membersByFamily['10'] = [_owner, _brother];
    await _openFamily(tester, '10');

    expect(remote.fetchMembersCalls, ['10', '10']);
    expect(find.text('Rihan'), findsOneWidget);
  });

  testWidgets('handles a missing name, unknown values, a non-active status, '
      'many members and the signed-in member', (tester) async {
    remote.membersByFamily['10'] = [
      // The signed-in test user has account ID 1 — membership ID differs.
      const FamilyMember(id: '77', userId: '1', displayName: 'Asha Verma'),
      FamilyMember.fromJson(const {'member_id': 78}),
      const FamilyMember(
        id: '79',
        userId: '9',
        displayName: 'Dev',
        relationship: 'step_father',
        permissionValue: 'location_only',
        status: 'pending',
      ),
      for (var i = 0; i < 12; i++)
        FamilyMember(
          id: '${100 + i}',
          userId: '${200 + i}',
          displayName: 'Kid',
        ),
    ];
    await _start(tester);
    await _openFamily(tester, '10');
    expect(tester.takeException(), isNull);

    expect(find.text('Asha Verma (You)'), findsOneWidget);
    // Membership ID 1 would be a different person: only user.id counts.
    expect(find.textContaining('(You)'), findsOneWidget);

    final unnamed = find.byKey(const ValueKey('78'));
    expect(
      find.descendant(of: unnamed, matching: find.text('Unnamed member')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: unnamed, matching: find.byIcon(Icons.person_rounded)),
      findsOneWidget,
    );

    expect(find.text('Step Father'), findsOneWidget);
    expect(find.text('Location Only'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Owner'), findsNothing);

    // All 15 are rendered and the last one and Leave Group are reachable.
    expect(find.text('15'), findsOneWidget);
    expect(find.text('Kid'), findsNWidgets(12));
    await tester.scrollUntilVisible(
      find.text('Leave Group'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Leave Group').hitTestable(), findsOneWidget);
  });

  testWidgets('member rows fit a small screen with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    remote.membersByFamily['10'] = [
      const FamilyMember(
        id: '1',
        displayName: 'Mohammad Rihanuddin Chauhan-Verma The Third',
        relationship: 'great_grandfather_in_law',
        permissionValue: 'emergency_only',
        status: 'invitation_pending',
        isOwner: true,
      ),
    ];
    await _start(tester);
    // At this size the card starts below the fold: bring it fully on screen.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('10')),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('10')));
    await tester.pump();
    await _openFamily(tester, '10');

    expect(find.text('Emergency Only'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Add Member, Leave Group and member taps behave as before', (
    tester,
  ) async {
    remote.membersByFamily['10'] = [_owner, _brother];
    await _start(tester);
    await _openFamily(tester, '10');

    await tester.tap(find.text('Rihan'));
    await tester.pumpAndSettle();
    expect(find.text('Member Detail'), findsOneWidget);
    expect(find.text('Brother'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('+ Add Member'));
    await tester.pumpAndSettle();
    expect(find.text('Invite Member'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Leave Group'));
    await tester.pump();
    await tester.tap(find.text('Leave Group'));
    await tester.pumpAndSettle();
    expect(find.text('Leave Safe Circle?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Leave Safe Circle?'), findsNothing);

    // Cancelling sent nothing: only reads were made.
    expect(remote.createCalls, isEmpty);
    expect(remote.mutationCalls, isEmpty);
    expect(remote.fetchMembersCalls, ['10']);
  });
}
