import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/family/data/family_remote_data_source.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/domain/family_invitation.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_controller.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_invitation_providers.dart';

import '../auth/test_doubles.dart';
import 'family_test_doubles.dart';

const _smiths = FamilyGroup(id: '12', name: 'The Smiths', typeValue: 'home');

late FakeFamilyRemoteDataSource remote;
late FakeAuthLocalStorage local;

ProviderContainer _container() {
  final container = ProviderContainer(
    overrides: familyTestOverrides(remote, local: local),
  );
  addTearDown(container.dispose);
  // Keep the auto-disposed providers alive between reads, as a screen would.
  container.listen(familyInviteProvider, (_, _) {});
  container.listen(pendingInvitationsProvider, (_, _) {});
  return container;
}

Future<InviteResult> _send(
  ProviderContainer container, {
  String? familyId = '12',
  String name = 'Rayyan',
  String mobile = '98765 43211',
  FamilyRelationship? relationship = FamilyRelationship.brother,
  PermissionLevel? permission = PermissionLevel.view,
}) => container
    .read(familyInviteProvider.notifier)
    .send(
      familyId: familyId,
      name: name,
      mobile: mobile,
      relationship: relationship,
      permission: permission,
    );

void main() {
  setUp(() {
    remote = FakeFamilyRemoteDataSource([_smiths]);
    local = FakeAuthLocalStorage()..token = 'stored-token';
  });

  group('FamilyInviteController', () {
    test('sends the E.164 number and documented values exactly once', () async {
      final container = _container();
      remote.inviteImpl = (_) async => const SentInvitation(
        message: 'Invitation sent.',
        invitation: FamilyInvitation(id: '81', statusValue: 'pending'),
      );

      final result = await _send(
        container,
        permission: PermissionLevel.emergencyOnly,
      );

      expect(result.outcome, InviteOutcome.sent);
      expect(result.mobile, '+919876543211');
      expect(result.sent?.invitation?.id, '81');
      expect(remote.inviteCalls, [
        (
          familyId: '12',
          name: 'Rayyan',
          mobile: '+919876543211',
          relationship: FamilyRelationship.brother,
          permission: PermissionLevel.emergencyOnly,
        ),
      ]);
      final state = container.read(familyInviteProvider);
      expect(state.isSending, isFalse);
      expect(state.error, isNull);
    });

    test('the name is trimmed before it is sent', () async {
      final container = _container();

      final result = await _send(container, name: '  Rayyan Khan \n');

      expect(result.outcome, InviteOutcome.sent);
      expect(remote.inviteCalls.single.name, 'Rayyan Khan');
    });

    test('an empty or whitespace-only name sends nothing', () async {
      for (final name in ['', '   ', '\t\n']) {
        final container = _container();

        final result = await _send(container, name: name);

        expect(result.outcome, InviteOutcome.invalid, reason: '"$name"');
        expect(container.read(familyInviteProvider).fieldErrors, {
          'name': "Enter the member's name",
        });
      }
      expect(remote.inviteCalls, isEmpty);
    });

    test('invalid input sends nothing and names each field', () async {
      final container = _container();

      final result = await _send(
        container,
        name: ' ',
        mobile: '12345',
        relationship: null,
        permission: null,
      );

      expect(result.outcome, InviteOutcome.invalid);
      expect(remote.inviteCalls, isEmpty);
      expect(container.read(familyInviteProvider).fieldErrors, {
        'name': "Enter the member's name",
        'mobile': 'Enter a valid mobile number',
        'relationship': 'Select a relationship',
        'permission': 'Select a permission level',
      });
    });

    test('no family selected sends nothing', () async {
      final container = _container();
      final result = await _send(container, familyId: null);
      expect(result.outcome, InviteOutcome.invalid);
      expect(remote.inviteCalls, isEmpty);
      expect(
        container.read(familyInviteProvider).error,
        'Create a Safe Circle before adding members.',
      );
    });

    test("the user's own number is refused locally", () async {
      final container = _container();
      final result = await _send(
        container,
        mobile: testAuthUserComplete.mobile,
      );
      expect(result.outcome, InviteOutcome.invalid);
      expect(remote.inviteCalls, isEmpty);
    });

    test('a second tap while sending is ignored — one POST only', () async {
      final container = _container();
      final gate = Completer<SentInvitation>();
      remote.inviteImpl = (_) => gate.future;

      final first = _send(container);
      expect(container.read(familyInviteProvider).isSending, isTrue);
      final second = await _send(container);
      expect(second.outcome, InviteOutcome.busy);

      gate.complete(const SentInvitation());
      expect((await first).outcome, InviteOutcome.sent);
      expect(remote.inviteCalls, hasLength(1));
    });

    test('permission, conflict and validation errors are explained and '
        'never retried', () async {
      final cases = <Object, Object>{
        const UnauthorizedException(
          'You are not authorized to perform this action.',
          statusCode: 403,
        ): 'Only the owner or an admin of this Safe Circle can invite '
            'members.',
        const ServerException(
          'The server returned an unexpected response.',
          statusCode: 409,
        ): 'This number is already a member or already has a pending '
            'invitation.',
        const ServerException(
          'This user already has a pending invitation.',
          statusCode: 409,
        ): 'This user already has a pending invitation.',
        const ServerException('Too many requests.', statusCode: 429):
            'Too many requests.',
      };
      for (final MapEntry(key: error, value: message) in cases.entries) {
        remote.inviteCalls.clear();
        remote.inviteImpl = (_) async => throw error;
        final container = _container();

        final result = await _send(container);

        expect(result.outcome, InviteOutcome.failed, reason: '$error');
        expect(container.read(familyInviteProvider).error, message);
        expect(remote.inviteCalls, hasLength(1));
      }
    });

    test('422 field errors are shown on their fields', () async {
      remote.inviteImpl = (_) async => throw const ValidationException(
        'The given data was invalid.',
        fieldErrors: {
          'mobile': ['The mobile must be a valid E.164 number.'],
        },
      );
      final container = _container();

      await _send(container);

      final state = container.read(familyInviteProvider);
      expect(state.fieldErrors, {
        'mobile': 'The mobile must be a valid E.164 number.',
      });
      expect(state.error, isNull);
    });

    test('a 422 name error is kept on the name field and is not a '
        'success', () async {
      remote.inviteImpl = (_) async => throw const ValidationException(
        'The name field is required.',
        fieldErrors: {
          'name': ['The name field is required.'],
        },
      );
      final container = _container();

      final result = await _send(container);

      expect(result.outcome, InviteOutcome.failed);
      expect(result.sent, isNull);
      final state = container.read(familyInviteProvider);
      expect(state.fieldErrors, {'name': 'The name field is required.'});
      expect(state.error, isNull);
      expect(state.isSending, isFalse);
      expect(remote.inviteCalls, hasLength(1));
    });

    test("the backend's success message is returned", () async {
      remote.inviteImpl = (_) async =>
          const SentInvitation(message: 'Family invitation sent successfully.');
      final container = _container();

      final result = await _send(container);

      expect(result.outcome, InviteOutcome.sent);
      expect(result.sent?.message, 'Family invitation sent successfully.');
    });

    test('a timeout or 5xx warns that the invitation may exist', () async {
      for (final error in <Object>[
        const RequestTimeoutException('timed out'),
        const ServerException('boom', statusCode: 500),
      ]) {
        remote.inviteImpl = (_) async => throw error;
        final container = _container();
        await _send(container);
        expect(
          container.read(familyInviteProvider).error,
          contains('The invitation may still have been created'),
        );
      }
    });

    test('401 clears the session', () async {
      remote.inviteImpl = (_) async => throw const UnauthorizedException(
        'Unauthenticated.',
        statusCode: 401,
      );
      final container = _container();

      final result = await _send(container);

      expect(result.outcome, InviteOutcome.sessionExpired);
      expect(
        container.read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
    });
  });

  group('pendingInvitationsProvider', () {
    test('loads the signed-in user\'s invitations from the backend', () async {
      remote.invitations.add(
        const FamilyInvitation(id: '81', familyName: 'The Smiths'),
      );
      final container = _container();

      final list = await container.read(pendingInvitationsProvider.future);

      expect(list.single.id, '81');
      expect(remote.fetchInvitationsCount, 1);
    });

    test('a failure is an error, never an empty list; 401 clears the '
        'session', () async {
      remote.fetchInvitationsImpl = () async =>
          throw const UnauthorizedException(
            'Unauthenticated.',
            statusCode: 401,
          );
      final container = _container();

      await expectLater(
        container.read(pendingInvitationsProvider.future),
        throwsA(isA<UnauthorizedException>()),
      );
      expect(
        container.read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
    });
  });

  group('InvitationResponseController', () {
    Future<ProviderContainer> loaded() async {
      remote.invitations.add(
        const FamilyInvitation(id: '81', familyId: '30', familyName: 'Guptas'),
      );
      final container = _container();
      await container.read(familyProvider.notifier).loadFamilies();
      await container.read(pendingInvitationsProvider.future);
      return container;
    }

    test('accept: POSTs once, then refreshes the pending list and the '
        'family list', () async {
      final container = await loaded();
      final familyFetches = remote.fetchCount;
      final invitationFetches = remote.fetchInvitationsCount;
      remote.acceptImpl = (id) async {
        remote.invitations.clear();
        remote.families.add(const FamilyGroup(id: '30', name: 'Guptas'));
        return 'Invitation accepted.';
      };

      final result = await container
          .read(invitationResponseProvider.notifier)
          .respond('81', InvitationAction.accept);
      await container.read(pendingInvitationsProvider.future);
      await pumpEventQueue();

      expect(result.outcome, InvitationResponseOutcome.done);
      expect(result.message, 'Invitation accepted.');
      expect(remote.acceptCalls, ['81']);
      expect(remote.rejectCalls, isEmpty);
      expect(remote.fetchInvitationsCount, invitationFetches + 1);
      expect(remote.fetchCount, familyFetches + 1);
      expect(container.read(pendingInvitationsProvider).value, isEmpty);
      expect(container.read(familyProvider).groupById('30')?.name, 'Guptas');
    });

    test('reject: refreshes the pending list but not the families', () async {
      final container = await loaded();
      final familyFetches = remote.fetchCount;

      final result = await container
          .read(invitationResponseProvider.notifier)
          .respond('81', InvitationAction.reject);
      await container.read(pendingInvitationsProvider.future);

      expect(result.outcome, InvitationResponseOutcome.done);
      expect(remote.rejectCalls, ['81']);
      expect(remote.fetchCount, familyFetches);
      expect(container.read(pendingInvitationsProvider).value, isEmpty);
    });

    test('410 is "expired", 409/404 "unavailable"; both re-fetch the list '
        'and no family is assumed joined', () async {
      for (final (status, outcome, message) in [
        (
          410,
          InvitationResponseOutcome.expired,
          'This invitation has expired.',
        ),
        (
          409,
          InvitationResponseOutcome.unavailable,
          'This invitation has already been handled.',
        ),
        (
          404,
          InvitationResponseOutcome.unavailable,
          'This invitation or Safe Circle could not be found.',
        ),
      ]) {
        remote.invitations.clear();
        final container = await loaded();
        final familyFetches = remote.fetchCount;
        final invitationFetches = remote.fetchInvitationsCount;
        remote.acceptImpl = (_) async => throw ServerException(
          'The server returned an unexpected response.',
          statusCode: status,
        );

        final result = await container
            .read(invitationResponseProvider.notifier)
            .respond('81', InvitationAction.accept);
        await container.read(pendingInvitationsProvider.future);

        expect(result.outcome, outcome, reason: 'HTTP $status');
        expect(result.message, message);
        expect(
          container.read(invitationResponseProvider).errors['81'],
          message,
        );
        expect(remote.fetchInvitationsCount, invitationFetches + 1);
        expect(remote.fetchCount, familyFetches);
        expect(remote.acceptCalls.last, '81');
      }
    });

    test('a network failure keeps the list, is not retried, and warns the '
        'outcome is unknown', () async {
      final container = await loaded();
      final invitationFetches = remote.fetchInvitationsCount;
      remote.rejectImpl = (_) async => throw const NetworkException('offline');

      final result = await container
          .read(invitationResponseProvider.notifier)
          .respond('81', InvitationAction.reject);

      expect(result.outcome, InvitationResponseOutcome.failed);
      expect(result.message, contains('It may still have been rejected'));
      expect(remote.rejectCalls, ['81']);
      expect(remote.fetchInvitationsCount, invitationFetches);
    });

    test('a second tap on the same invitation is ignored', () async {
      final container = await loaded();
      final gate = Completer<String?>();
      remote.acceptImpl = (_) => gate.future;
      final notifier = container.read(invitationResponseProvider.notifier);

      final first = notifier.respond('81', InvitationAction.accept);
      expect(
        container.read(invitationResponseProvider).inFlight['81'],
        InvitationAction.accept,
      );
      expect(
        (await notifier.respond('81', InvitationAction.reject)).outcome,
        InvitationResponseOutcome.busy,
      );

      gate.complete(null);
      await first;
      expect(remote.acceptCalls, ['81']);
      expect(remote.rejectCalls, isEmpty);
      expect(container.read(invitationResponseProvider).inFlight, isEmpty);
    });

    test('401 clears the session', () async {
      final container = await loaded();
      remote.acceptImpl = (_) async => throw const UnauthorizedException(
        'Unauthenticated.',
        statusCode: 401,
      );

      final result = await container
          .read(invitationResponseProvider.notifier)
          .respond('81', InvitationAction.accept);

      expect(result.outcome, InvitationResponseOutcome.sessionExpired);
      expect(
        container.read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
    });
  });
}
