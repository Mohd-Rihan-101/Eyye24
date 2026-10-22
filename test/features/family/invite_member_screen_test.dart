import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/demo/demo_mode.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/data/family_remote_data_source.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/domain/family_invitation.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/family/presentation/screens/invite_member_screen.dart';

import 'family_test_doubles.dart';

const _family = FamilyGroup(id: '12', name: 'The Smiths', typeValue: 'home');

late FakeFamilyRemoteDataSource remote;

/// The Invite Member screen pushed over a stub "dashboard", so a success
/// can pop back to it. [demo] covers both build modes: invitations are a
/// real API now, so they behave the same in each.
Widget _app({bool demo = false}) => ProviderScope(
  overrides: [
    ...familyTestOverrides(remote),
    demoModeProvider.overrideWithValue(demo),
  ],
  child: MaterialApp.router(
    theme: AppTheme.light,
    routerConfig: GoRouter(
      initialLocation: '/invite',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) =>
              const Scaffold(body: Text('DASHBOARD STUB')),
          routes: [
            GoRoute(
              path: 'invite',
              builder: (context, state) =>
                  const InviteMemberScreen(familyId: '12'),
            ),
          ],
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

Future<void> _fill(WidgetTester tester, {String mobile = '98765 43299'}) async {
  await tester.enterText(find.byType(TextFormField), mobile);
  await _tap(tester, 'Sister');
  await _tap(tester, 'Emergency Only');
}

void main() {
  setUp(() => remote = FakeFamilyRemoteDataSource([_family]));

  testWidgets('offers exactly the documented relationships and permissions', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.textContaining('Invite someone to The Smiths'), findsOneWidget);
    for (final relationship in FamilyRelationship.values) {
      expect(find.text(relationship.label), findsOneWidget);
    }
    expect(find.text('Spouse'), findsNothing);
    for (final level in PermissionLevel.values) {
      expect(find.text(level.label), findsOneWidget);
    }
  });

  testWidgets('validation errors send nothing', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _tap(tester, 'Send Invite');

    expect(find.text('Enter a mobile number'), findsOneWidget);
    expect(find.text('Select a relationship'), findsOneWidget);
    expect(find.text('Select a permission level'), findsOneWidget);
    expect(remote.inviteCalls, isEmpty);
  });

  for (final demo in [false, true]) {
    testWidgets('a valid submit POSTs once and reports success only after '
        'the backend confirms (demo mode: $demo)', (tester) async {
      remote.inviteImpl = (_) async =>
          const SentInvitation(message: 'Invitation sent successfully.');
      await tester.pumpWidget(_app(demo: demo));
      await tester.pumpAndSettle();

      await _fill(tester);
      await _tap(tester, 'Send Invite');

      expect(remote.inviteCalls, [
        (
          familyId: '12',
          mobile: '+919876543299',
          relationship: FamilyRelationship.sister,
          permission: PermissionLevel.emergencyOnly,
        ),
      ]);
      expect(find.text('DASHBOARD STUB'), findsOneWidget);
      expect(find.text('Invitation sent successfully.'), findsOneWidget);
    });
  }

  testWidgets('without a backend message, the sent number is confirmed', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _fill(tester);
    await _tap(tester, 'Send Invite');

    expect(find.text('Invitation sent to +919876543299.'), findsOneWidget);
  });

  testWidgets('a 403 keeps the form open with the reason and shows no '
      'success', (tester) async {
    remote.inviteImpl = (_) async => throw const UnauthorizedException(
      'You are not authorized to perform this action.',
      statusCode: 403,
    );
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _fill(tester);
    await _tap(tester, 'Send Invite');

    expect(find.text('DASHBOARD STUB'), findsNothing);
    expect(
      find.text(
        'Only the owner or an admin of this Safe Circle can invite members.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Invitation sent'), findsNothing);
  });

  testWidgets('a 422 field error is shown under the mobile field', (
    tester,
  ) async {
    remote.inviteImpl = (_) async => throw const ValidationException(
      'Invalid.',
      fieldErrors: {
        'mobile': ['No EYYE24 account uses this number.'],
      },
    );
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _fill(tester);
    await _tap(tester, 'Send Invite');

    expect(find.text('No EYYE24 account uses this number.'), findsOneWidget);
  });
}
