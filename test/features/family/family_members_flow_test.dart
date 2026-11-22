import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/features/family/data/family_remote_data_source.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/domain/family_invitation.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_members_draft.dart';
import 'package:eyye24_app/features/family/presentation/screens/family_add_member_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/family_invitation_sent_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/family_members_screen.dart';

import 'family_test_doubles.dart';

const _family = FamilyGroup(id: '12', name: 'The Smiths', typeValue: 'home');

late FakeFamilyRemoteDataSource remote;

Widget _app({String initial = RoutePaths.familySetupMembers}) => ProviderScope(
  overrides: familyTestOverrides(remote),
  child: MaterialApp.router(
    routerConfig: GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: RoutePaths.familySetupMembers,
          builder: (context, state) =>
              FamilyMembersScreen(familyId: state.extra as String? ?? '12'),
        ),
        GoRoute(
          path: RoutePaths.familySetupAddMember,
          builder: (context, state) =>
              FamilyAddMemberScreen(familyId: state.extra as String? ?? '12'),
        ),
        GoRoute(
          path: RoutePaths.familySetupInvitationSent,
          builder: (context, state) => FamilyInvitationSentScreen(
            invitation: state.extra as SentFamilyInvitation,
          ),
        ),
        GoRoute(
          path: RoutePaths.locationPermission,
          builder: (context, state) =>
              const Scaffold(body: Text('LOCATION PERMISSION STUB')),
        ),
      ],
    ),
  ),
);

final _nameField = find.byType(TextFormField).at(0);
final _mobileField = find.byType(TextFormField).at(1);

Future<void> _fillAndSubmit(WidgetTester tester) async {
  await tester.enterText(_nameField, ' Asha ');
  await tester.enterText(_mobileField, '9876543299');
  await tester.ensureVisible(find.text('Select Relationship'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Select Relationship'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Father').last);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Admin'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Admin'));
  await tester.pump();
  await tester.ensureVisible(find.text('Send Invite'));
  await tester.tap(find.text('Send Invite'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => remote = FakeFamilyRemoteDataSource([_family]));

  testWidgets('Add Family Members renders with an empty state initially', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(find.text('Add Family Members'), findsOneWidget);
    expect(
      find.text('Invite your family members to your safety circle.'),
      findsOneWidget,
    );
    expect(find.text('+ Add Member'), findsOneWidget);
    expect(find.text('Build your Safe Circle'), findsOneWidget);
    expect(find.text('Continue to Location Setup'), findsOneWidget);
  });

  testWidgets('Continue to Location Setup navigates to Location Permission', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continue to Location Setup'));
    await tester.tap(find.text('Continue to Location Setup'));
    await tester.pumpAndSettle();
    expect(find.text('LOCATION PERMISSION STUB'), findsOneWidget);
  });

  testWidgets('+ Add Member opens the Add Family Member form', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ Add Member'));
    await tester.pumpAndSettle();
    expect(find.text('Add Family Member'), findsOneWidget);
    expect(find.text('Name'), findsOneWidget);
    expect(find.text('Mobile Number'), findsOneWidget);
    expect(find.text('Relationship'), findsOneWidget);
    expect(find.text('Permission Level'), findsOneWidget);
    expect(find.text('View Only'), findsOneWidget);
    expect(find.text('Admin'), findsOneWidget);
    expect(find.text('Emergency Only'), findsOneWidget);
    expect(find.text('Send Invite'), findsOneWidget);
  });

  testWidgets('Empty mobile number and missing selections show errors', (
    tester,
  ) async {
    await tester.pumpWidget(_app(initial: RoutePaths.familySetupAddMember));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Send Invite'));
    await tester.tap(find.text('Send Invite'));
    await tester.pump();
    expect(find.text("Enter the member's name"), findsOneWidget);
    expect(find.text('Enter a mobile number'), findsOneWidget);
    expect(find.text('Select a relationship'), findsOneWidget);
    expect(find.text('Select a permission level'), findsOneWidget);
    expect(find.text('Invitation Prepared Successfully'), findsNothing);
  });

  testWidgets('Short mobile number is rejected', (tester) async {
    await tester.pumpWidget(_app(initial: RoutePaths.familySetupAddMember));
    await tester.pumpAndSettle();
    await tester.enterText(_mobileField, '123');
    await tester.pump();
    expect(find.text('Enter a valid 10-digit mobile number'), findsOneWidget);
  });

  testWidgets('Valid submit POSTs the invitation once, then shows the '
      "backend's confirmation", (tester) async {
    remote.inviteImpl = (_) async => const SentInvitation(
      message: 'Invitation sent successfully.',
      invitation: FamilyInvitation(id: '81', statusValue: 'pending'),
    );
    await tester.pumpWidget(_app(initial: RoutePaths.familySetupAddMember));
    await tester.pumpAndSettle();
    await _fillAndSubmit(tester);

    expect(remote.inviteCalls, [
      (
        familyId: '12',
        name: 'Asha',
        mobile: '+919876543299',
        relationship: FamilyRelationship.father,
        permission: PermissionLevel.admin,
      ),
    ]);
    expect(find.text('Invitation Sent'), findsOneWidget);
    expect(find.text('Invitation sent successfully.'), findsOneWidget);
    expect(find.text('+919876543299'), findsOneWidget);
    expect(find.text('Father'), findsOneWidget);
    expect(find.text('Admin'), findsOneWidget);
    // The backend's own status.
    expect(find.text('Pending'), findsOneWidget);
  });

  testWidgets('without a status from the backend, none is claimed', (
    tester,
  ) async {
    await tester.pumpWidget(_app(initial: RoutePaths.familySetupAddMember));
    await tester.pumpAndSettle();
    await _fillAndSubmit(tester);

    expect(find.text('Invitation Sent'), findsOneWidget);
    expect(find.text('Awaiting response'), findsOneWidget);
    expect(find.text('Pending'), findsNothing);
  });

  testWidgets('a backend error stays on the form with the reason, and no '
      'success is shown', (tester) async {
    remote.inviteImpl = (_) async => throw const ServerException(
      'This mobile number already has a pending invitation.',
      statusCode: 409,
    );
    await tester.pumpWidget(_app(initial: RoutePaths.familySetupAddMember));
    await tester.pumpAndSettle();
    await _fillAndSubmit(tester);

    expect(find.text('Invitation Sent'), findsNothing);
    expect(
      find.text('This mobile number already has a pending invitation.'),
      findsOneWidget,
    );
    expect(remote.inviteCalls, hasLength(1));
  });

  testWidgets('Back to Family returns to the list with the sent invitation', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ Add Member'));
    await tester.pumpAndSettle();
    await _fillAndSubmit(tester);

    await tester.ensureVisible(find.text('Back to Family'));
    await tester.tap(find.text('Back to Family'));
    await tester.pumpAndSettle();

    expect(find.text('Add Family Members'), findsOneWidget);
    expect(find.text('Build your Safe Circle'), findsNothing);
    expect(find.text('+919876543299'), findsOneWidget);
    expect(find.text('Father · Invited'), findsOneWidget);
  });

  testWidgets('small screen with keyboard does not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(initial: RoutePaths.familySetupAddMember));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
