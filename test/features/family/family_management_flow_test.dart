// Widget flows for the Family management and Join Code screens, driven
// against FakeFamilyRemoteDataSource — nothing reaches the real backend.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/domain/family_join_code.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/family/presentation/screens/edit_family_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/family_dashboard_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/family_setup_join_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/invite_member_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/join_code_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/join_requests_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/pending_invitations_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/safe_circle_screen.dart';

import 'family_test_doubles.dart';

const _ownerFamily = FamilyGroup(
  id: '12',
  name: 'The Smiths',
  typeValue: 'home',
  isOwner: true,
  myPermission: 'admin',
  membersCount: 2,
);

const _viewerFamily = FamilyGroup(
  id: '12',
  name: 'The Smiths',
  typeValue: 'home',
  isOwner: false,
  myPermission: 'view',
);

/// The signed-in test user (account id 1) as the owner.
const _me = FamilyMember(
  id: '10',
  userId: '1',
  displayName: 'Asha Verma',
  permissionValue: 'admin',
  status: 'active',
  isOwner: true,
);

const _brother = FamilyMember(
  id: '42',
  userId: '13',
  displayName: 'Rihan',
  permissionValue: 'view',
  relationship: 'brother',
  status: 'active',
);

late FakeFamilyRemoteDataSource remote;

Widget _app({String initial = RoutePaths.safeCircle, Object? extra}) {
  final router = GoRouter(
    initialLocation: initial,
    initialExtra: extra,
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
        path: RoutePaths.familyMemberDetail,
        builder: (context, state) => memberDetailFromExtra(state.extra),
      ),
      GoRoute(
        path: RoutePaths.familyInvite,
        builder: (context, state) =>
            InviteMemberScreen(familyId: state.extra as String?),
      ),
      GoRoute(
        path: RoutePaths.familyEdit,
        builder: (context, state) =>
            EditFamilyScreen(familyId: state.extra as String?),
      ),
      GoRoute(
        path: RoutePaths.familyJoinRequests,
        builder: (context, state) =>
            JoinRequestsScreen(familyId: state.extra as String?),
      ),
      GoRoute(
        path: RoutePaths.familyJoinCode,
        builder: (context, state) =>
            JoinCodeScreen(familyId: state.extra as String?),
      ),
      GoRoute(
        path: RoutePaths.familyJoin,
        builder: (context, state) => const JoinFamilyScreen(),
      ),
      GoRoute(
        path: RoutePaths.familyInvitations,
        builder: (context, state) => const PendingInvitationsScreen(),
      ),
    ],
  );
  return ProviderScope(
    overrides: familyTestOverrides(remote),
    child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
  );
}

Future<void> _tall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2600);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _openDashboard(WidgetTester tester) async {
  await tester.pumpWidget(_app());
  await tester.pumpAndSettle();
  await _tap(tester, find.text('The Smiths'));
}

void main() {
  setUp(() {
    remote = FakeFamilyRemoteDataSource([_ownerFamily])
      ..membersByFamily['12'] = [_me, _brother]
      ..joinCodes['12'] = const JoinCodeInfo(code: 'EY8KD72P', enabled: true);
  });

  group('Dashboard role', () {
    testWidgets('Owner/Admin sees Edit, Add Member, Join requests and Join '
        'Code; the owner is told to transfer before leaving', (tester) async {
      await _tall(tester);
      await _openDashboard(tester);

      expect(find.byTooltip('Edit Safe Circle'), findsOneWidget);
      expect(find.text('+ Add Member'), findsOneWidget);
      expect(find.text('Join requests'), findsOneWidget);
      expect(find.text('Join Code'), findsOneWidget);
      expect(find.textContaining('transfer ownership to another'), findsOne);
    });

    testWidgets('a view-only member does not get Owner/Admin actions', (
      tester,
    ) async {
      await _tall(tester);
      remote.families
        ..clear()
        ..add(_viewerFamily);
      await _openDashboard(tester);

      expect(find.byTooltip('Edit Safe Circle'), findsNothing);
      expect(find.text('+ Add Member'), findsNothing);
      expect(find.text('Join requests'), findsNothing);
      expect(find.text('Leave Group'), findsOneWidget);

      await _tap(tester, find.text('Rihan'));
      expect(find.text('Manage Permission'), findsNothing);
      expect(find.text('Remove Member'), findsNothing);
      expect(find.text('Transfer Ownership'), findsNothing);
    });
  });

  group('Member Detail', () {
    testWidgets('Manage Permission sends PATCH and shows the refreshed level', (
      tester,
    ) async {
      await _tall(tester);
      await _openDashboard(tester);
      await _tap(tester, find.text('Rihan'));
      expect(find.text('View'), findsOneWidget);

      await _tap(tester, find.text('Manage Permission'));
      await tester.tap(find.text('Emergency Only'));
      await _tap(tester, find.text('Save'));

      expect(remote.mutationCalls.single.$1, 'updateMemberPermission');
      expect(
        remote.mutationCalls.single.$2['permission'],
        PermissionLevel.emergencyOnly,
      );
      expect(find.text('Permission updated.'), findsOneWidget);
      // Re-read from the re-fetched members list.
      expect(find.text('Emergency Only'), findsOneWidget);
    });

    testWidgets('Remove Member: DELETE after confirming, back to a dashboard '
        'without them', (tester) async {
      await _tall(tester);
      await _openDashboard(tester);
      await _tap(tester, find.text('Rihan'));

      await _tap(tester, find.text('Remove Member'));
      expect(find.text('Remove member?'), findsOneWidget);
      await _tap(tester, find.text('Remove'));

      expect(remote.mutationCalls.single.$1, 'removeMember');
      expect(find.text('Rihan was removed.'), findsOneWidget);
      expect(find.byType(FamilyDashboardScreen), findsOneWidget);
      expect(find.text('Rihan'), findsNothing);
    });

    testWidgets('a failed removal keeps the member and shows why', (
      tester,
    ) async {
      await _tall(tester);
      remote.beforeMutation = (_) async => throw const UnauthorizedException(
        'You are not authorized to perform this action.',
        statusCode: 403,
      );
      await _openDashboard(tester);
      await _tap(tester, find.text('Rihan'));
      await _tap(tester, find.text('Remove Member'));
      await _tap(tester, find.text('Remove'));

      expect(
        find.text('Only the owner or an admin of this Safe Circle can do this.'),
        findsOneWidget,
      );
      expect(find.textContaining('was removed'), findsNothing);
      expect(find.text('Member Detail'), findsOneWidget);
    });

    testWidgets('Transfer Ownership is confirmed, then POSTed for that member', (
      tester,
    ) async {
      await _tall(tester);
      await _openDashboard(tester);
      await _tap(tester, find.text('Rihan'));

      await _tap(tester, find.text('Transfer Ownership'));
      expect(find.text('Transfer ownership?'), findsOneWidget);
      await _tap(tester, find.text('Cancel'));
      expect(remote.mutationCalls, isEmpty);

      await _tap(tester, find.text('Transfer Ownership'));
      await _tap(tester, find.text('Transfer'));

      expect(remote.mutationCalls.single.$1, 'transferOwnership');
      expect(remote.mutationCalls.single.$2['memberId'], '42');
      expect(find.text('Rihan is now the owner.'), findsOneWidget);
    });

    testWidgets('the owner row offers no permission change or removal', (
      tester,
    ) async {
      await _tall(tester);
      await _openDashboard(tester);
      await _tap(tester, find.text('Asha Verma (You)'));

      expect(find.text('Manage Permission'), findsNothing);
      expect(find.text('Remove Member'), findsNothing);
      expect(find.text('Transfer Ownership'), findsNothing);
    });
  });

  group('Join requests', () {
    testWidgets('loading, then the list; Approve makes them a member', (
      tester,
    ) async {
      await _tall(tester);
      remote.joinRequestsByFamily['12'] = [
        const FamilyMember(
          id: '58',
          displayName: 'Meera',
          relationship: 'sister',
          status: 'pending',
        ),
      ];
      await _openDashboard(tester);
      await _tap(tester, find.text('Join requests'));

      expect(find.text('Meera'), findsOneWidget);
      expect(find.text('Sister'), findsOneWidget);

      await _tap(tester, find.text('Approve'));

      expect(remote.mutationCalls.single.$1, 'approveJoinRequest');
      expect(find.text('Meera is now a member.'), findsOneWidget);
      expect(find.text('No pending requests'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Meera'), findsOneWidget); // In the members list now.
    });

    testWidgets('Reject asks first; an empty list says so', (tester) async {
      await _tall(tester);
      remote.joinRequestsByFamily['12'] = [
        const FamilyMember(id: '58', displayName: 'Meera'),
      ];
      await _openDashboard(tester);
      await _tap(tester, find.text('Join requests'));

      await _tap(tester, find.text('Reject'));
      expect(find.text('Reject request?'), findsOneWidget);
      await _tap(tester, find.text('Reject').last);

      expect(remote.mutationCalls.single.$1, 'rejectJoinRequest');
      expect(find.text('No pending requests'), findsOneWidget);
    });

    testWidgets('loading and error states (403 for a non-admin)', (
      tester,
    ) async {
      final gate = Completer<void>();
      remote = FakeFamilyRemoteDataSource([_ownerFamily]);
      final fake = _GatedJoinRequests(remote, gate);
      await tester.pumpWidget(
        ProviderScope(
          overrides: familyTestOverrides(fake),
          child: MaterialApp(
            theme: AppTheme.light,
            home: const JoinRequestsScreen(familyId: '12'),
          ),
        ),
      );
      await tester.pump();
      expect(find.bySemanticsLabel('Loading join requests'), findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();
      expect(
        find.text('Only the owner or an admin can see join requests.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  group('Join Code', () {
    testWidgets('shows the code; disabling and regenerating show the '
        'backend\'s new state', (tester) async {
      await _tall(tester);
      await _openDashboard(tester);
      await _tap(tester, find.text('Join Code'));

      expect(find.text('EY8KD72P'), findsOneWidget);

      await _tap(tester, find.byType(Switch));
      expect(remote.mutationCalls.single.$2, {
        'familyId': '12',
        'enabled': false,
      });
      expect(find.textContaining('This code is disabled'), findsOneWidget);

      await _tap(tester, find.text('Generate New Code'));
      expect(find.textContaining('stop working immediately'), findsOneWidget);
      await _tap(tester, find.text('Generate'));

      expect(remote.mutationCalls.last.$1, 'regenerateJoinCode');
      expect(find.text('NEWCODE1'), findsOneWidget);
      expect(find.text('EY8KD72P'), findsNothing);
    });

    testWidgets('cancelling Generate sends nothing', (tester) async {
      await _tall(tester);
      await tester.pumpWidget(_app(initial: RoutePaths.familyJoinCode, extra: '12'));
      await tester.pumpAndSettle();

      await _tap(tester, find.text('Generate New Code'));
      await _tap(tester, find.text('Cancel'));

      expect(remote.mutationCalls, isEmpty);
      expect(find.text('EY8KD72P'), findsOneWidget);
    });
  });

  testWidgets('Edit Safe Circle PATCHes the new name and the dashboard shows '
      'it', (tester) async {
    await _tall(tester);
    await _openDashboard(tester);
    await _tap(tester, find.byTooltip('Edit Safe Circle'));

    await tester.enterText(find.byType(TextField), 'Smith Villa');
    await _tap(tester, find.text('Villa'));
    await _tap(tester, find.text('Save Changes'));

    expect(remote.mutationCalls.single.$2, {
      'familyId': '12',
      'name': 'Smith Villa',
      'type': GroupType.villa,
    });
    expect(find.byType(FamilyDashboardScreen), findsOneWidget);
    expect(find.text('Smith Villa'), findsWidgets);
  });

  testWidgets('Join with a code: check → preview → request; the user is told '
      'it waits for approval', (tester) async {
    await _tall(tester);
    remote.validCodes['EY8KD72P'] = const JoinCodePreview(
      familyName: 'Chauhan Family',
      typeValue: 'villa',
      membersCount: 3,
    );
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Join with a code'));

    await tester.enterText(find.byType(TextField), 'ey8kd72p');
    await _tap(tester, find.text('Check Code'));

    expect(find.text('Chauhan Family'), findsOneWidget);
    expect(find.text('3 members'), findsOneWidget);
    expect(find.textContaining('does not add you'), findsOneWidget);

    await _tap(tester, find.text('Send Join Request'));
    expect(find.text('Select a relationship'), findsOneWidget);

    await _tap(tester, find.text('Brother'));
    await _tap(tester, find.text('Send Join Request'));

    expect(remote.mutationCalls.map((c) => c.$1), [
      'validateJoinCode',
      'joinFamily',
    ]);
    expect(find.textContaining('once its owner or an admin approves'), findsOne);
    // Not shown as a member anywhere.
    await _tap(tester, find.text('Back to Safe Circle'));
    expect(find.text('Chauhan Family'), findsNothing);
  });

  testWidgets('an invalid Join Code is reported and nothing is joined', (
    tester,
  ) async {
    await _tall(tester);
    // The backend's own 404 message is shown (the default text for a 404
    // without one is covered in family_management_controller_test.dart).
    remote.beforeMutation = (_) async =>
        throw const ServerException('Invalid join code.', statusCode: 404);
    await tester.pumpWidget(_app(initial: RoutePaths.familyJoin));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'WRONG123');
    await _tap(tester, find.text('Check Code'));

    expect(find.text('Invalid join code.'), findsOneWidget);
    expect(find.text('Send Join Request'), findsNothing);
    expect(remote.mutationCalls.map((c) => c.$1), ['validateJoinCode']);
  });
}

/// Holds `GET .../join-requests` until [gate] completes, then answers 403.
class _GatedJoinRequests extends FakeFamilyRemoteDataSource {
  _GatedJoinRequests(FakeFamilyRemoteDataSource base, this.gate)
    : super(base.families);

  final Completer<void> gate;

  @override
  Future<List<FamilyMember>> fetchJoinRequests(String familyId) async {
    await gate.future;
    throw const UnauthorizedException(
      'You are not authorized to perform this action.',
      statusCode: 403,
    );
  }
}
