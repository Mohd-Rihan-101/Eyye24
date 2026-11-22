import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/demo/demo_mode.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/core/widgets/app_button.dart';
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

final _nameField = find.widgetWithText(TextFormField, 'Name');
final _mobileField = find.widgetWithText(TextFormField, 'Mobile number');

Future<void> _fill(
  WidgetTester tester, {
  String name = 'Priya',
  String mobile = '98765 43299',
}) async {
  await tester.enterText(_nameField, name);
  await tester.enterText(_mobileField, mobile);
  await _tap(tester, 'Sister');
  await _tap(tester, 'Emergency Only');
}

/// Whether the TextField inside [field] accepts input.
bool _isEnabled(WidgetTester tester, Finder field) => tester
    .widget<TextField>(
      find.descendant(of: field, matching: find.byType(TextField)),
    )
    .enabled!;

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

    expect(find.text("Enter the member's name"), findsOneWidget);
    expect(find.text('Enter a mobile number'), findsOneWidget);
    expect(find.text('Select a relationship'), findsOneWidget);
    expect(find.text('Select a permission level'), findsOneWidget);
    expect(remote.inviteCalls, isEmpty);
  });

  testWidgets('shows Name above Mobile number, Relationship and Permission', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(_nameField, findsOneWidget);
    expect(find.text("Enter member's full name"), findsOneWidget);
    final top = [
      _nameField,
      _mobileField,
      find.text('Relationship'),
      find.text('Permission level'),
      find.text('Send Invite'),
    ].map((finder) => tester.getTopLeft(finder).dy).toList();
    expect(top, [...top]..sort());
  });

  testWidgets('a whitespace-only name is rejected and sends nothing', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _fill(tester, name: '    ');
    await _tap(tester, 'Send Invite');

    expect(find.text("Enter the member's name"), findsOneWidget);
    expect(remote.inviteCalls, isEmpty);

    // Editing the name clears its error.
    await tester.enterText(_nameField, 'P');
    await tester.pump();
    expect(find.text("Enter the member's name"), findsNothing);
  });

  testWidgets('sends the trimmed name with the E.164 number and API values', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.enterText(_nameField, '  Rayyan  ');
    await tester.enterText(_mobileField, '8171571476');
    await _tap(tester, 'Brother');
    await _tap(tester, 'View');
    await _tap(tester, 'Send Invite');

    expect(remote.inviteCalls, [
      (
        familyId: '12',
        name: 'Rayyan',
        mobile: '+918171571476',
        relationship: FamilyRelationship.brother,
        permission: PermissionLevel.view,
      ),
    ]);
  });

  testWidgets('the name field is disabled while the invitation is sending', (
    tester,
  ) async {
    final gate = Completer<SentInvitation>();
    remote.inviteImpl = (_) => gate.future;
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _fill(tester);

    expect(_isEnabled(tester, _nameField), isTrue);
    await tester.ensureVisible(find.text('Send Invite'));
    await tester.tap(find.text('Send Invite'));
    await tester.pump();

    expect(_isEnabled(tester, _nameField), isFalse);
    expect(_isEnabled(tester, _mobileField), isFalse);
    // A second tap while sending is ignored.
    await tester.tap(find.byType(AppButton), warnIfMissed: false);
    await tester.pump();
    expect(remote.inviteCalls, hasLength(1));

    gate.complete(const SentInvitation());
    await tester.pumpAndSettle();
    expect(find.text('DASHBOARD STUB'), findsOneWidget);
  });

  testWidgets('a 422 name error is shown under the Name field, with no '
      'success', (tester) async {
    remote.inviteImpl = (_) async => throw const ValidationException(
      'The name field is required.',
      fieldErrors: {
        'name': ['The name field is required.'],
      },
    );
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _fill(tester);
    await _tap(tester, 'Send Invite');

    expect(
      find.descendant(
        of: _nameField,
        matching: find.text('The name field is required.'),
      ),
      findsOneWidget,
    );
    expect(find.text('DASHBOARD STUB'), findsNothing);
    expect(find.textContaining('Invitation sent'), findsNothing);
  });

  testWidgets('a network failure never reports success', (tester) async {
    remote.inviteImpl = (_) async => throw const NetworkException('offline');
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _fill(tester);
    await _tap(tester, 'Send Invite');

    expect(find.text('DASHBOARD STUB'), findsNothing);
    expect(find.textContaining('Invitation sent'), findsNothing);
    expect(remote.inviteCalls, hasLength(1));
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
          name: 'Priya',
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
