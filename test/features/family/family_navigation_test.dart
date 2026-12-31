import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/presentation/screens/create_family_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/family_dashboard_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/invite_member_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/safe_circle_screen.dart';

import 'family_test_doubles.dart';

GoRouter _familyRouter() {
  return GoRouter(
    initialLocation: RoutePaths.safeCircle,
    routes: [
      GoRoute(
        path: RoutePaths.safeCircle,
        builder: (context, state) => const SafeCircleScreen(),
      ),
      GoRoute(
        path: RoutePaths.familyCreate,
        builder: (context, state) => const CreateFamilyScreen(),
      ),
      GoRoute(
        path: RoutePaths.familyInvite,
        builder: (context, state) => const InviteMemberScreen(),
      ),
      GoRoute(
        path: RoutePaths.familyDashboard,
        builder: (context, state) =>
            FamilyDashboardScreen(familyId: state.extra as String?),
      ),
      GoRoute(
        path: RoutePaths.familyMemberDetail,
        builder: (context, state) =>
            memberDetailFromExtra(state.extra),
      ),
    ],
  );
}

Widget _app(FakeFamilyRemoteDataSource remote) => ProviderScope(
  overrides: familyTestOverrides(remote),
  child: MaterialApp.router(
    theme: AppTheme.light,
    routerConfig: _familyRouter(),
  ),
);

void main() {
  testWidgets(
    'full Safe Circle → Create → list → Dashboard → Invite navigation works '
    'on backend data',
    (tester) async {
      final remote = FakeFamilyRemoteDataSource();
      await tester.pumpWidget(_app(remote));
      await tester.pumpAndSettle();

      // Safe Circle empty state (the backend returned no families).
      expect(find.text('No Safe Circle yet'), findsOneWidget);

      await tester.tap(find.text('Create Family Group'));
      await tester.pumpAndSettle();
      expect(find.text('Create Family Group'), findsOneWidget); // app bar title

      await tester.enterText(find.byType(TextFormField), 'The Smiths');
      await tester.tap(find.text('Create Group'));
      await tester.pumpAndSettle();

      // Back on the list, now showing the family the backend created.
      expect(remote.createCalls, hasLength(1));
      expect(find.text('No Safe Circle yet'), findsNothing);
      expect(find.text('The Smiths'), findsOneWidget);

      await tester.tap(find.text('The Smiths'));
      await tester.pumpAndSettle();

      // Dashboard for that family: backend count, and no invented members
      // (the fake members endpoint returns none for it).
      expect(find.text('The Smiths'), findsWidgets);
      expect(find.text('1 member'), findsOneWidget);
      expect(remote.fetchMembersCalls, ['101']);
      expect(find.text('No members yet'), findsOneWidget);
      expect(find.text('You (You)'), findsNothing);

      await tester.tap(find.text('+ Add Member'));
      await tester.pumpAndSettle();
      expect(find.text('Invite Member'), findsOneWidget);
    },
  );

  testWidgets('tapping a card opens that family, not just the first one', (
    tester,
  ) async {
    final remote = FakeFamilyRemoteDataSource(const [
      FamilyGroup(id: '12', name: 'The Smiths', typeValue: 'home'),
      FamilyGroup(
        id: '13',
        name: 'Beach House',
        typeValue: 'villa',
        membersCount: 4,
      ),
    ]);
    await tester.pumpWidget(_app(remote));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Beach House'));
    await tester.pumpAndSettle();

    expect(find.text('Beach House'), findsWidgets);
    expect(find.text('4 members'), findsOneWidget);
    expect(find.text('+ Add Member'), findsOneWidget);
  });

  testWidgets('families that share a name open by their own ID', (
    tester,
  ) async {
    final remote = FakeFamilyRemoteDataSource(const [
      FamilyGroup(id: '9', name: 'Test Family', membersCount: 2),
      FamilyGroup(id: '8', name: 'Test Family', membersCount: 5),
      FamilyGroup(id: '7', name: 'Test Family', membersCount: 7),
    ]);
    await tester.pumpWidget(_app(remote));
    await tester.pumpAndSettle();
    expect(find.text('Test Family'), findsNWidgets(3));

    for (final (id, members) in const [
      ('7', '7 members'),
      ('9', '2 members'),
    ]) {
      await tester.ensureVisible(find.byKey(ValueKey(id)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(id)));
      await tester.pumpAndSettle();

      // On that family's dashboard (it has the invite action).
      expect(find.text('+ Add Member'), findsOneWidget);
      expect(find.text(members), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('the pinned Create Family Group action opens the create form', (
    tester,
  ) async {
    final remote = FakeFamilyRemoteDataSource(const [
      // CHANGED 2026-12-20 (one circle per user): Create is offered only
      // when `is_owner` says the user owns none.
      FamilyGroup(
        id: '12',
        name: 'The Smiths',
        typeValue: 'home',
        isOwner: false,
      ),
    ]);
    await tester.pumpWidget(_app(remote));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create Family Group'));
    await tester.pumpAndSettle();

    expect(find.text('Family/Group name'), findsOneWidget);
    expect(find.text('Create Group'), findsOneWidget);
    expect(remote.createCalls, isEmpty);
  });

  testWidgets(
    'Leave Group: confirming POSTs /leave once, then the refreshed list no '
    'longer has the family',
    (tester) async {
      final remote = FakeFamilyRemoteDataSource(const [
        FamilyGroup(
          id: '12',
          name: 'The Smiths',
          typeValue: 'home',
          isOwner: false,
          myPermission: 'view',
        ),
      ]);
      await tester.pumpWidget(_app(remote));
      await tester.pumpAndSettle();

      await tester.tap(find.text('The Smiths'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Leave Group'));
      await tester.tap(find.text('Leave Group'));
      await tester.pumpAndSettle();
      expect(find.text('Leave Safe Circle?'), findsOneWidget);

      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();

      expect(remote.mutationCalls, hasLength(1));
      expect(remote.mutationCalls.single.$1, 'leaveFamily');
      expect(remote.mutationCalls.single.$2, {'familyId': '12'});
      expect(find.text('You left The Smiths.'), findsOneWidget);
      // Back on Safe Circle, showing the backend's (now empty) list.
      expect(find.text('No Safe Circle yet'), findsOneWidget);
    },
  );

  testWidgets(
    'the Owner is asked to transfer ownership first; nothing is sent',
    (tester) async {
      final remote = FakeFamilyRemoteDataSource(const [
        FamilyGroup(
          id: '12',
          name: 'The Smiths',
          typeValue: 'home',
          isOwner: true,
          myPermission: 'admin',
        ),
      ]);
      await tester.pumpWidget(_app(remote));
      await tester.pumpAndSettle();
      await tester.tap(find.text('The Smiths'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Leave Group'));
      await tester.tap(find.text('Leave Group'));
      await tester.pumpAndSettle();

      expect(find.text('Transfer ownership first'), findsOneWidget);
      expect(find.text('Leave Safe Circle?'), findsNothing);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(remote.mutationCalls, isEmpty);
      expect(remote.families, hasLength(1));
    },
  );

  testWidgets(
    'a failed leave keeps the family and shows the backend\'s reason',
    (tester) async {
      final remote = FakeFamilyRemoteDataSource(const [
        FamilyGroup(id: '12', name: 'The Smiths', typeValue: 'home'),
      ])..beforeMutation = (_) async => throw const ServerException(
          'Owner must transfer ownership before leaving.',
          statusCode: 409,
        );
      await tester.pumpWidget(_app(remote));
      await tester.pumpAndSettle();
      await tester.tap(find.text('The Smiths'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Leave Group'));
      await tester.tap(find.text('Leave Group'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();

      expect(
        find.text('Owner must transfer ownership before leaving.'),
        findsOneWidget,
      );
      expect(find.textContaining('You left'), findsNothing);
      expect(remote.families, hasLength(1));
    },
  );
}
