import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/family/presentation/providers/demo_family_controller.dart';
import 'package:eyye24_app/features/family/presentation/screens/family_dashboard_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/invite_member_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/member_detail_screen.dart';
import 'package:eyye24_app/features/home/presentation/screens/home_screen.dart';

import '../../support/demo_test_doubles.dart';
import '../auth/test_doubles.dart';
import 'family_member_test.dart' show brotherJson;
import 'family_test_doubles.dart';

const _family = FamilyGroup(
  id: '10',
  name: 'The Smiths',
  typeValue: 'home',
  membersCount: 1,
);

late FakeFamilyRemoteDataSource remote;
late FakeLocalStore store;
late RecordingInterceptor api;

/// The real dashboard → invite → member-detail screens for a signed-in user
/// with one backend family, in demo mode (the default).
Widget _app({String initial = RoutePaths.familyDashboard}) => ProviderScope(
  overrides: [
    ...familyTestOverrides(remote),
    localStoreProvider.overrideWithValue(store),
    recordApiCalls(api),
  ],
  child: MaterialApp.router(
    theme: AppTheme.light,
    routerConfig: GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: RoutePaths.home,
          builder: (context, state) => const HomeScreen(),
        ),
        GoRoute(
          path: RoutePaths.familyDashboard,
          builder: (context, state) =>
              const FamilyDashboardScreen(familyId: '10'),
        ),
        GoRoute(
          path: RoutePaths.familyInvite,
          builder: (context, state) =>
              InviteMemberScreen(familyId: state.extra as String?),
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

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.pumpAndSettle();
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

/// Adds a demo invitation the way a demo build created them before the
/// invitation API existed (the form now sends real invitations). Existing
/// on-device demo records must keep working.
Future<void> _invite(
  WidgetTester tester, {
  required String mobile,
  String name = '',
  PermissionLevel permission = PermissionLevel.view,
}) async {
  ProviderScope.containerOf(tester.element(find.byType(FamilyDashboardScreen)))
      .read(demoFamilyProvider.notifier)
      .invite(
        familyId: '10',
        name: name,
        mobileNumber: mobile,
        permission: permission,
      );
  await tester.pumpAndSettle();
}

/// Tall enough that the dashboard's sections are laid out together.
void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(() {
    remote = FakeFamilyRemoteDataSource([_family]);
    store = FakeLocalStore();
    api = RecordingInterceptor();
  });

  testWidgets('in demo mode the invite form sends a real invitation and '
      'creates no demo record', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _tap(tester, '+ Add Member');
    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Ravi');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mobile number'),
      '9000000001',
    );
    await _tap(tester, 'Brother');
    await _tap(tester, 'Admin');
    await _tap(tester, 'Send Invite');

    expect(remote.inviteCalls.single.name, 'Ravi');
    expect(remote.inviteCalls.single.mobile, '+919000000001');
    expect(find.text('Invitation sent to +919000000001.'), findsOneWidget);
    expect(find.text('Invitations'), findsNothing);
    expect(store.values, isEmpty);
  });

  testWidgets('an existing demo invitation is shown labelled, masked, and '
      'apart from the backend count', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    final fetchesBefore = remote.fetchCount;

    await _invite(
      tester,
      mobile: '9000000001',
      name: 'Ravi',
      permission: PermissionLevel.admin,
    );

    expect(find.text('Invitations'), findsOneWidget);
    expect(find.text('Ravi'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.textContaining('•••• 0001'), findsOneWidget);
    expect(find.textContaining('9000000001'), findsNothing);
    // Not a member, and the backend count is untouched.
    expect(find.text('1 member'), findsOneWidget);

    expect(api.requests, isEmpty);
    expect(remote.inviteCalls, isEmpty);
    expect(remote.fetchCount, fetchesBefore);
    // Saved for this user only.
    expect(store.values.keys.single, 'eyye24_local_demo_family_1');
  });

  test('the demo layer still refuses a number it already holds', () {
    final container = ProviderContainer(
      overrides: [
        ...familyTestOverrides(remote),
        localStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    final demo = container.read(demoFamilyProvider.notifier);

    expect(
      demo.invite(
        familyId: '10',
        mobileNumber: '9000000001',
        permission: PermissionLevel.view,
      ),
      isNull,
    );
    for (final taken in ['+91 90000 00001', testAuthUserComplete.mobile]) {
      expect(
        demo.invite(
          familyId: '10',
          mobileNumber: taken,
          permission: PermissionLevel.view,
          existingNumbers: [testAuthUserComplete.mobile],
        ),
        DemoInviteError.duplicate,
      );
    }
  });

  testWidgets('accepting turns the invitation into a demo member whose '
      'permission can be changed and who can be removed', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _invite(tester, mobile: '9000000001', name: 'Ravi');

    await _tap(tester, 'Mark accepted');

    expect(find.text('Invitations'), findsNothing);
    expect(find.text('Demo'), findsOneWidget);
    // Counted apart from the backend's members.
    expect(find.text('1 member + 1 demo'), findsOneWidget);

    await _tap(tester, 'Ravi');
    expect(find.text('DEMO MEMBER'), findsOneWidget);
    expect(find.textContaining('on this device only'), findsOneWidget);
    expect(find.text('View'), findsOneWidget);

    await _tap(tester, 'Manage Permission');
    await tester.tap(find.text('Emergency Only'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.text('Permission updated for this demo member.'),
      findsOneWidget,
    );
    expect(find.text('Emergency Only'), findsOneWidget);
    expect(find.textContaining('Not connected yet'), findsNothing);

    await _tap(tester, 'Remove Member');
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    // Back on the dashboard without the demo member.
    expect(find.text('Member Detail'), findsNothing);
    expect(find.text('Ravi'), findsNothing);
    expect(find.text('1 member'), findsOneWidget);
    expect(api.requests, isEmpty);
  });

  testWidgets('declined, invite again and cancel states', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _invite(tester, mobile: '9000000001');

    await _tap(tester, 'Mark declined');
    expect(find.text('Declined'), findsOneWidget);
    expect(find.text('Mark accepted'), findsNothing);

    await _tap(tester, 'Invite again');
    expect(find.text('Pending'), findsOneWidget);

    await _tap(tester, 'Cancel');
    expect(find.text('Invitations'), findsNothing);
    expect(find.text('Invited member'), findsNothing);
  });

  testWidgets('a backend member\'s permission change goes to the real API, '
      'never to the demo store', (tester) async {
    remote.membersByFamily['10'] = [FamilyMember.fromJson(brotherJson)];
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _tap(tester, remote.membersByFamily['10']!.single.displayName);
    expect(find.text('DEMO MEMBER'), findsNothing);
    await _tap(tester, 'Manage Permission');
    await tester.tap(find.text('Admin').last);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(remote.mutationCalls.single.$1, 'updateMemberPermission');
    expect(remote.mutationCalls.single.$2['permission'], PermissionLevel.admin);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MemberDetailScreen)),
    );
    expect(container.read(demoFamilyProvider), isEmpty);
  });

  testWidgets('Home\'s Safe Circle summary shows demo members beside the '
      'backend count', (tester) async {
    await tester.pumpWidget(_app(initial: RoutePaths.home));
    await tester.pumpAndSettle();
    expect(find.text('1 member'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeScreen)),
    );
    final demo = container.read(demoFamilyProvider.notifier)
      ..invite(
        familyId: '10',
        mobileNumber: '9000000001',
        permission: PermissionLevel.view,
      );
    demo.setStatus(
      container.read(demoFamilyProvider).single.id,
      DemoInvitationStatus.accepted,
    );
    await tester.pumpAndSettle();

    expect(find.text('1 member + 1 demo'), findsOneWidget);
  });

  group('persistence', () {
    ProviderContainer containerFor(AuthUser user) {
      final container = ProviderContainer(
        overrides: [
          authRemoteDataSourceProvider.overrideWithValue(
            FakeAuthRemoteDataSource(),
          ),
          authLocalStorageProvider.overrideWithValue(FakeAuthLocalStorage()),
          localStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(authSessionProvider.notifier)
          .setAuthenticated(user: user, isProfileComplete: true);
      return container;
    }

    test('demo invitations are restored for the same user and never shown '
        'to another account', () async {
      final first = containerFor(testAuthUserComplete);
      first
          .read(demoFamilyProvider.notifier)
          .invite(
            familyId: '10',
            name: 'Ravi',
            mobileNumber: '9000000001',
            permission: PermissionLevel.admin,
          );
      await pumpEventQueue();

      final again = containerFor(testAuthUserComplete);
      again.read(demoFamilyProvider);
      await pumpEventQueue();
      final restored = again.read(demoFamilyProvider).single;
      expect(restored.name, 'Ravi');
      expect(restored.permission, PermissionLevel.admin);
      expect(restored.status, DemoInvitationStatus.pending);

      final other = containerFor(
        const AuthUser(id: 2, mobile: '+919000000002'),
      );
      other.read(demoFamilyProvider);
      await pumpEventQueue();
      expect(other.read(demoFamilyProvider), isEmpty);
    });

    test('logout and account switch drop the list from memory', () async {
      final container = containerFor(testAuthUserComplete);
      container
          .read(demoFamilyProvider.notifier)
          .invite(
            familyId: '10',
            mobileNumber: '9000000001',
            permission: PermissionLevel.view,
          );
      expect(container.read(demoFamilyProvider), hasLength(1));

      await container.read(authSessionProvider.notifier).logout();
      await pumpEventQueue();

      expect(container.read(demoFamilyProvider), isEmpty);
    });
  });
}
