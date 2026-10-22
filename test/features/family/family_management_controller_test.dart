import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/domain/family_invitation.dart';
import 'package:eyye24_app/features/family/domain/family_join_code.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_controller.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_management_providers.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_providers.dart';

import 'family_test_doubles.dart';

const _smiths = FamilyGroup(
  id: '12',
  name: 'The Smiths',
  typeValue: 'home',
  isOwner: true,
  myPermission: 'admin',
);

const _brother = FamilyMember(
  id: '42',
  userId: '13',
  displayName: 'Rihan',
  permissionValue: 'view',
  relationship: 'brother',
  status: 'active',
);

const _request = FamilyMember(
  id: '58',
  userId: '70',
  displayName: 'Asha',
  relationship: 'sister',
  status: 'pending',
);

late FakeFamilyRemoteDataSource remote;

ProviderContainer _container() {
  final container = ProviderContainer(overrides: familyTestOverrides(remote));
  addTearDown(container.dispose);
  // Keep the auto-disposed providers alive between reads, as a screen would.
  container.listen(familyMembersProvider('12'), (_, _) {});
  container.listen(joinRequestsProvider('12'), (_, _) {});
  container.listen(joinCodeProvider('12'), (_, _) {});
  container.listen(joinFamilyProvider, (_, _) {});
  return container;
}

FamilyActionController _actions(ProviderContainer c) =>
    c.read(familyActionProvider.notifier);

/// Lets the list load and any not-awaited refreshes finish.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  setUp(() {
    remote = FakeFamilyRemoteDataSource([_smiths])
      ..membersByFamily['12'] = [_brother]
      ..joinRequestsByFamily['12'] = [_request]
      ..joinCodes['12'] = const JoinCodeInfo(code: 'EY8KD72P', enabled: true);
  });

  group('FamilyRole', () {
    test('owner and admin may manage; a view member may not', () {
      expect(FamilyRole.of(_smiths).mayManage, isTrue);
      expect(FamilyRole.of(_smiths).mustTransferBeforeLeaving, isTrue);

      const admin = FamilyGroup(
        id: '1',
        name: 'A',
        isOwner: false,
        myPermission: 'admin',
      );
      expect(FamilyRole.of(admin).mayManage, isTrue);
      expect(FamilyRole.of(admin).mayTransferOwnership, isFalse);
      expect(FamilyRole.of(admin).mustTransferBeforeLeaving, isFalse);

      const viewer = FamilyGroup(
        id: '1',
        name: 'A',
        isOwner: false,
        myPermission: 'view',
      );
      expect(FamilyRole.of(viewer).mayManage, isFalse);
      expect(FamilyRole.of(viewer).mayTransferOwnership, isFalse);
    });

    test('unknown role offers the actions and leaves the decision to the '
        'backend; the member row fills gaps', () {
      const unknown = FamilyGroup(id: '1', name: 'A');
      expect(FamilyRole.of(unknown).mayManage, isTrue);
      expect(FamilyRole.of(unknown).mustTransferBeforeLeaving, isFalse);

      final role = FamilyRole.of(
        unknown,
        members: const [
          FamilyMember(
            id: '1',
            displayName: 'Me',
            permissionValue: 'view',
            isCurrentUser: true,
          ),
        ],
      );
      expect(role.isOwner, isFalse);
      expect(role.mayManage, isFalse);
    });
  });

  group('FamilyActionController', () {
    test('update sends only changed fields, then refreshes the list', () async {
      final c = _container();
      await _settle();
      final before = remote.fetchCount;

      final result = await _actions(c).updateFamily(
        current: _smiths,
        name: '  The Smiths ',
        type: GroupType.mansion,
      );
      await _settle();

      expect(result.isDone, isTrue);
      expect(remote.mutationCalls.single.$2, {
        'familyId': '12',
        'name': null,
        'type': GroupType.mansion,
      });
      expect(remote.fetchCount, greaterThan(before));
      expect(c.read(familyProvider).groupById('12')?.type, GroupType.mansion);
    });

    test('update with no change or a blank name sends nothing', () async {
      final c = _container();

      final same = await _actions(c).updateFamily(
        current: _smiths,
        name: 'The Smiths',
        type: GroupType.home,
      );
      final blank = await _actions(c).updateFamily(
        current: _smiths,
        name: '  ',
        type: GroupType.home,
      );

      expect(same.outcome, FamilyActionOutcome.invalid);
      expect(blank.fieldErrors['name'], isNotNull);
      expect(remote.mutationCalls, isEmpty);
    });

    test('a 422 is returned per field', () async {
      remote.beforeMutation = (_) async => throw const ValidationException(
        'Invalid.',
        fieldErrors: {
          'name': ['The name may not be greater than 100 characters.'],
        },
      );
      final c = _container();

      final result = await _actions(c).updateFamily(
        current: _smiths,
        name: 'x' * 200,
        type: GroupType.home,
      );

      expect(result.outcome, FamilyActionOutcome.failed);
      expect(
        result.fieldErrors['name'],
        'The name may not be greater than 100 characters.',
      );
    });

    test('permission change re-fetches the members list', () async {
      final c = _container();
      await c.read(familyMembersProvider('12').future);
      expect(remote.fetchMembersCalls, ['12']);

      final result = await _actions(c).updateMemberPermission(
        familyId: '12',
        member: _brother,
        permission: PermissionLevel.admin,
      );
      final members = await c.read(familyMembersProvider('12').future);

      expect(result.isDone, isTrue);
      expect(result.message, 'Permission updated.');
      expect(remote.fetchMembersCalls, ['12', '12']);
      expect(members.single.permissionLevel, PermissionLevel.admin);
    });

    test('choosing the current permission sends nothing', () async {
      final c = _container();
      final result = await _actions(c).updateMemberPermission(
        familyId: '12',
        member: _brother,
        permission: PermissionLevel.view,
      );
      expect(result.outcome, FamilyActionOutcome.invalid);
      expect(remote.mutationCalls, isEmpty);
    });

    test('remove: the member is gone after the refresh', () async {
      final c = _container();
      await c.read(familyMembersProvider('12').future);

      final result = await _actions(
        c,
      ).removeMember(familyId: '12', member: _brother);
      final members = await c.read(familyMembersProvider('12').future);

      expect(result.isDone, isTrue);
      expect(members, isEmpty);
    });

    test('a second tap while one is in flight is ignored', () async {
      final gate = Completer<void>();
      remote.beforeMutation = (_) => gate.future;
      final c = _container();

      final first = _actions(c).removeMember(familyId: '12', member: _brother);
      expect(
        c.read(familyActionProvider).isBusy(FamilyActionKeys.remove('12', '42')),
        isTrue,
      );
      final second = await _actions(
        c,
      ).removeMember(familyId: '12', member: _brother);
      gate.complete();
      await first;

      expect(second.outcome, FamilyActionOutcome.busy);
      expect(remote.mutationCalls, hasLength(1));
      expect(c.read(familyActionProvider).inFlight, isEmpty);
    });

    test('the Owner cannot leave: nothing is sent', () async {
      final c = _container();
      final result = await _actions(
        c,
      ).leaveFamily(_smiths, FamilyRole.of(_smiths));

      expect(result.outcome, FamilyActionOutcome.invalid);
      expect(result.message, contains('Transfer ownership'));
      expect(remote.mutationCalls, isEmpty);
    });

    test('a member leaves; the refreshed list no longer has the family', () async {
      final c = _container();
      await _settle();
      const member = FamilyGroup(
        id: '12',
        name: 'The Smiths',
        isOwner: false,
        myPermission: 'view',
      );

      final result = await _actions(
        c,
      ).leaveFamily(member, FamilyRole.of(member));
      await _settle();

      expect(result.isDone, isTrue);
      expect(remote.mutationCalls.single.$1, 'leaveFamily');
      expect(c.read(familyProvider).groups, isEmpty);
    });

    test('transfer sends the member and refuses self/owner targets', () async {
      final c = _container();

      final self = await _actions(c).transferOwnership(
        familyId: '12',
        member: _brother.copyWith(isCurrentUser: true),
      );
      expect(self.outcome, FamilyActionOutcome.invalid);

      final result = await _actions(
        c,
      ).transferOwnership(familyId: '12', member: _brother);
      expect(result.isDone, isTrue);
      expect(remote.mutationCalls.single.$2, {
        'familyId': '12',
        'memberId': '42',
      });
    });

    test('documented statuses get specific text when the backend sends no '
        'message', () async {
      final c = _container();
      Future<FamilyActionResult> withError(Object error) {
        remote.beforeMutation = (_) async => throw error;
        return _actions(c).transferOwnership(familyId: '12', member: _brother);
      }

      final e403 = await withError(
        const UnauthorizedException(
          'You are not authorized to perform this action.',
          statusCode: 403,
        ),
      );
      expect(e403.message, 'Only the current owner can transfer ownership.');
      expect(e403.statusCode, 403);
      // A 403 is a permission answer, not an expired session.
      expect(
        c.read(authSessionProvider).status,
        AuthSessionStatus.authenticated,
      );

      final e409 = await withError(
        const ServerException(
          'The server returned an unexpected response.',
          statusCode: 409,
        ),
      );
      expect(e409.message, 'Ownership can only be given to an active member.');

      final backend = await withError(
        const ServerException('Member is not active.', statusCode: 409),
      );
      expect(backend.message, 'Member is not active.');
    });

    test('404/409 re-fetch (the backend answered); a timeout says the '
        'outcome is unknown', () async {
      final c = _container();
      await c.read(familyMembersProvider('12').future);

      remote.beforeMutation = (_) async =>
          throw const ServerException('Gone.', statusCode: 404);
      await _actions(c).removeMember(familyId: '12', member: _brother);
      await c.read(familyMembersProvider('12').future);
      expect(remote.fetchMembersCalls, ['12', '12']);

      remote.beforeMutation = (_) async =>
          throw const RequestTimeoutException('The request timed out.');
      final timeout = await _actions(
        c,
      ).removeMember(familyId: '12', member: _brother);
      expect(timeout.message, contains('may still have been removed'));
    });

    test('401 clears the session', () async {
      remote.beforeMutation = (_) async => throw const UnauthorizedException(
        'Unauthenticated.',
        statusCode: 401,
      );
      final c = _container();

      final result = await _actions(c).regenerateJoinCode('12');

      expect(result.outcome, FamilyActionOutcome.sessionExpired);
      expect(
        c.read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
    });

    test('approve moves the request into members; reject only removes it', () async {
      final c = _container();
      expect(await c.read(joinRequestsProvider('12').future), hasLength(1));

      final approved = await _actions(
        c,
      ).respondToJoinRequest(familyId: '12', request: _request, approve: true);
      expect(approved.isDone, isTrue);
      expect(await c.read(joinRequestsProvider('12').future), isEmpty);
      final members = await c.read(familyMembersProvider('12').future);
      expect(members.map((m) => m.id), contains('58'));

      remote.joinRequestsByFamily['12']!.add(
        const FamilyMember(id: '59', displayName: 'Ravi', status: 'pending'),
      );
      c.invalidate(joinRequestsProvider('12'));
      await c.read(joinRequestsProvider('12').future);
      await _actions(c).respondToJoinRequest(
        familyId: '12',
        request: const FamilyMember(id: '59', displayName: 'Ravi'),
        approve: false,
      );
      expect(await c.read(joinRequestsProvider('12').future), isEmpty);
      expect(
        remote.mutationCalls.map((call) => call.$1),
        ['approveJoinRequest', 'rejectJoinRequest'],
      );
    });

    test('regenerate and enable/disable re-fetch the Join Code', () async {
      final c = _container();
      expect((await c.read(joinCodeProvider('12').future)).code, 'EY8KD72P');

      await _actions(c).regenerateJoinCode('12');
      final regenerated = await c.read(joinCodeProvider('12').future);
      expect(regenerated.code, 'NEWCODE1');
      expect(regenerated.code, isNot('EY8KD72P'));

      await _actions(c).setJoinCodeEnabled(familyId: '12', enabled: false);
      final disabled = await c.read(joinCodeProvider('12').future);
      expect(disabled.enabled, isFalse);
      expect(disabled.code, 'NEWCODE1');
      expect(remote.fetchJoinCodeCount, 3);
    });
  });

  group('JoinFamilyController', () {
    const preview = JoinCodePreview(familyName: 'Chauhan Family', familyId: '7');

    test('validate normalises the code and shows the family, joining '
        'nothing', () async {
      remote.validCodes['EY8KD72P'] = preview;
      final c = _container();
      await _settle();

      final ok = await c
          .read(joinFamilyProvider.notifier)
          .validate(' ey8k-d72p ');

      expect(ok, isTrue);
      final state = c.read(joinFamilyProvider);
      expect(state.step, JoinFamilyStep.preview);
      expect(state.code, 'EY8KD72P');
      expect(state.preview?.familyName, 'Chauhan Family');
      // Only the check was sent — no join request, no new family.
      expect(remote.mutationCalls.map((call) => call.$1), ['validateJoinCode']);
      expect(remote.families.map((g) => g.id), ['12']);
    });

    test('an empty code is a field error; an unknown code (404) says it is '
        'not valid', () async {
      final c = _container();
      final notifier = c.read(joinFamilyProvider.notifier);

      expect(await notifier.validate('  '), isFalse);
      expect(c.read(joinFamilyProvider).fieldErrors['join_code'], isNotNull);
      expect(remote.mutationCalls, isEmpty);

      remote.beforeMutation = (_) async => throw const ServerException(
        'The server returned an unexpected response.',
        statusCode: 404,
      );
      expect(await notifier.validate('NOPE1234'), isFalse);
      expect(
        c.read(joinFamilyProvider).error,
        'This Join Code is not valid. Check it and try again.',
      );
    });

    test('submit needs a relationship, then sends {join_code, relationship} '
        'and ends pending approval', () async {
      remote.validCodes['EY8KD72P'] = preview;
      final c = _container();
      final notifier = c.read(joinFamilyProvider.notifier);
      await notifier.validate('EY8KD72P');

      expect(await notifier.submit(null), isFalse);
      expect(
        c.read(joinFamilyProvider).fieldErrors['relationship'],
        'Select a relationship',
      );

      expect(await notifier.submit(FamilyRelationship.brother), isTrue);
      expect(c.read(joinFamilyProvider).step, JoinFamilyStep.submitted);
      expect(remote.mutationCalls.last.$2, {
        'joinCode': 'EY8KD72P',
        'relationship': FamilyRelationship.brother,
      });
    });

    test('a 409 (already requested / member) keeps the preview with the '
        'reason', () async {
      remote.validCodes['EY8KD72P'] = preview;
      final c = _container();
      final notifier = c.read(joinFamilyProvider.notifier);
      await notifier.validate('EY8KD72P');

      remote.beforeMutation = (method) async {
        if (method == 'joinFamily') {
          throw const ServerException(
            'You already have a pending request.',
            statusCode: 409,
          );
        }
      };
      expect(await notifier.submit(FamilyRelationship.sister), isFalse);

      final state = c.read(joinFamilyProvider);
      expect(state.step, JoinFamilyStep.preview);
      expect(state.error, 'You already have a pending request.');
    });

    test('a 5xx on submit keeps the preview, says the request may still '
        'have been sent, and is not resent automatically', () async {
      remote.validCodes['EY8KD72P'] = preview;
      final c = _container();
      final notifier = c.read(joinFamilyProvider.notifier);
      await notifier.validate('EY8KD72P');

      remote.beforeMutation = (method) async {
        if (method == 'joinFamily') {
          throw const ServerException('Server Error', statusCode: 500);
        }
      };
      expect(await notifier.submit(FamilyRelationship.son), isFalse);

      final state = c.read(joinFamilyProvider);
      expect(state.step, JoinFamilyStep.preview);
      expect(state.preview?.familyName, 'Chauhan Family');
      expect(state.error, startsWith('Our server is having trouble'));
      expect(state.error, contains('may still have been sent'));
      expect(
        remote.mutationCalls.where((call) => call.$1 == 'joinFamily'),
        hasLength(1),
      );
    });

    test('editing the code drops the old preview', () async {
      remote.validCodes['EY8KD72P'] = preview;
      final c = _container();
      final notifier = c.read(joinFamilyProvider.notifier);
      await notifier.validate('EY8KD72P');

      notifier.codeChanged();

      expect(c.read(joinFamilyProvider).step, JoinFamilyStep.enterCode);
      expect(c.read(joinFamilyProvider).preview, isNull);
    });
  });
}
