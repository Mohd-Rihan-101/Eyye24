import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/domain/family_invitation.dart';
import 'package:eyye24_app/features/family/presentation/screens/pending_invitations_screen.dart';
import 'package:eyye24_app/features/family/presentation/screens/safe_circle_screen.dart';

import 'family_test_doubles.dart';

late FakeFamilyRemoteDataSource remote;

final _future = DateTime.now().toUtc().add(const Duration(days: 6));

FamilyInvitation _invitation(
  String id, {
  String family = 'The Guptas',
  String? status = 'pending',
  DateTime? expiresAt,
}) => FamilyInvitation(
  id: id,
  familyId: '3$id',
  familyName: family,
  inviterName: 'Ravi',
  relationship: 'brother',
  permissionValue: 'view',
  statusValue: status,
  expiresAt: expiresAt ?? _future,
);

Widget _app({String initial = RoutePaths.familyInvitations}) => ProviderScope(
  overrides: familyTestOverrides(remote),
  child: MaterialApp.router(
    theme: AppTheme.light,
    routerConfig: GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: RoutePaths.safeCircle,
          builder: (context, state) => const SafeCircleScreen(),
        ),
        GoRoute(
          path: RoutePaths.familyInvitations,
          builder: (context, state) => PendingInvitationsScreen(
            highlightInvitationId: state.uri.queryParameters['invitation_id'],
          ),
        ),
        GoRoute(
          path: RoutePaths.authMobileNumber,
          builder: (context, state) => const Text('LOGIN STUB'),
        ),
      ],
    ),
  ),
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => remote = FakeFamilyRemoteDataSource());

  testWidgets('shows what the API returned: family, inviter, relationship, '
      'permission, status and expiry', (tester) async {
    remote.invitations.add(_invitation('81'));
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(remote.fetchInvitationsCount, 1);
    expect(find.text('The Guptas'), findsOneWidget);
    expect(find.text('Invited by Ravi'), findsOneWidget);
    expect(
      find.text('Relationship: Brother · Permission: View'),
      findsOneWidget,
    );
    expect(find.text('Pending'), findsOneWidget);
    expect(find.textContaining('Expires '), findsOneWidget);
    expect(find.text('Accept'), findsOneWidget);
    expect(find.text('Reject'), findsOneWidget);
  });

  testWidgets('empty and error are distinct states; Retry re-fetches', (
    tester,
  ) async {
    remote.fetchInvitationsImpl = () async =>
        throw const ServerException('boom', statusCode: 500);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.textContaining('server is having trouble'), findsOneWidget);
    expect(find.text('No pending invitations'), findsNothing);

    remote.fetchInvitationsImpl = null;
    await _tap(tester, find.text('Retry'));

    expect(find.text('No pending invitations'), findsOneWidget);
    expect(remote.fetchInvitationsCount, 2);
  });

  testWidgets('accept asks first, then joins only after the backend confirms '
      'and refreshes the list', (tester) async {
    remote.invitations.add(_invitation('81'));
    remote.acceptImpl = (id) async {
      remote.invitations.clear();
      remote.families.add(const FamilyGroup(id: '381', name: 'The Guptas'));
      return null;
    };
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _tap(tester, find.text('Accept'));
    expect(find.text('Join The Guptas?'), findsOneWidget);
    await _tap(tester, find.text('Cancel'));
    expect(remote.acceptCalls, isEmpty);

    await _tap(tester, find.text('Accept'));
    await _tap(tester, find.widgetWithText(TextButton, 'Accept'));

    expect(remote.acceptCalls, ['81']);
    expect(
      find.text('Invitation accepted. You joined The Guptas.'),
      findsOneWidget,
    );
    expect(find.text('No pending invitations'), findsOneWidget);
    expect(remote.fetchInvitationsCount, 2);
  });

  testWidgets('reject asks first and shows the backend message', (
    tester,
  ) async {
    remote.invitations.add(_invitation('81'));
    remote.rejectImpl = (_) async {
      remote.invitations.clear();
      return 'Invitation rejected.';
    };
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _tap(tester, find.text('Reject'));
    expect(find.text('Reject invitation?'), findsOneWidget);
    await _tap(tester, find.widgetWithText(TextButton, 'Reject'));

    expect(remote.rejectCalls, ['81']);
    expect(remote.acceptCalls, isEmpty);
    expect(find.text('Invitation rejected.'), findsOneWidget);
  });

  testWidgets('a 410 from the backend explains the expiry and refreshes', (
    tester,
  ) async {
    remote.invitations.add(_invitation('81'));
    remote.acceptImpl = (_) async {
      remote.invitations
        ..clear()
        ..add(_invitation('81', status: 'expired'));
      throw const ServerException(
        'The server returned an unexpected response.',
        statusCode: 410,
      );
    };
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _tap(tester, find.text('Accept'));
    await _tap(tester, find.widgetWithText(TextButton, 'Accept'));

    expect(find.text('This invitation has expired.'), findsWidgets);
    expect(find.text('Expired'), findsOneWidget);
    // Expired: nothing left to answer.
    expect(find.text('Accept'), findsNothing);
  });

  testWidgets('an already expired or handled invitation offers no actions', (
    tester,
  ) async {
    remote.invitations.addAll([
      _invitation(
        '81',
        expiresAt: DateTime.now().toUtc().subtract(const Duration(hours: 1)),
      ),
      _invitation('82', family: 'The Khans', status: 'accepted'),
    ]);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('Expired'), findsWidgets);
    expect(find.text('Accepted'), findsOneWidget);
    expect(find.text('Accept'), findsNothing);
    expect(find.text('Reject'), findsNothing);
  });

  testWidgets('the invitation from a notification is listed first and '
      'highlighted', (tester) async {
    remote.invitations.addAll([
      _invitation('81', family: 'The Guptas'),
      _invitation('82', family: 'The Khans'),
    ]);
    await tester.pumpWidget(
      _app(initial: RoutePaths.familyInvitationsFor('82')),
    );
    await tester.pumpAndSettle();

    expect(find.text('From your notification'), findsOneWidget);
    final khans = tester.getTopLeft(find.text('The Khans')).dy;
    final guptas = tester.getTopLeft(find.text('The Guptas')).dy;
    expect(khans, lessThan(guptas));
  });

  testWidgets('a notification invitation that is no longer pending says so '
      'and shows nothing from the notification', (tester) async {
    remote.invitations.add(_invitation('81'));
    await tester.pumpWidget(
      _app(initial: RoutePaths.familyInvitationsFor('99')),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('no longer pending'), findsOneWidget);
    expect(find.text('From your notification'), findsNothing);
    expect(find.text('The Guptas'), findsOneWidget);
  });

  testWidgets('401 returns to Login', (tester) async {
    remote.invitations.add(_invitation('81'));
    remote.acceptImpl = (_) async =>
        throw const UnauthorizedException('Unauthenticated.', statusCode: 401);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _tap(tester, find.text('Accept'));
    await _tap(tester, find.widgetWithText(TextButton, 'Accept'));

    expect(find.text('LOGIN STUB'), findsOneWidget);
  });

  testWidgets('Safe Circle links to Pending Invitations, even with no family', (
    tester,
  ) async {
    await tester.pumpWidget(_app(initial: RoutePaths.safeCircle));
    await tester.pumpAndSettle();

    expect(find.text('No Safe Circle yet'), findsOneWidget);
    await _tap(tester, find.text('Pending invitations'));

    expect(find.text('No pending invitations'), findsOneWidget);
  });
}
