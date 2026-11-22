import 'package:flutter/widgets.dart' show Widget;
import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/family/data/family_remote_data_source.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/domain/family_invitation.dart';
import 'package:eyye24_app/features/family/domain/family_join_code.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_providers.dart';
import 'package:eyye24_app/features/family/presentation/screens/member_detail_screen.dart';

import '../auth/test_doubles.dart';

/// One recorded `POST /families/{id}/invitations`.
typedef InviteCall = ({
  String familyId,
  String name,
  String mobile,
  FamilyRelationship relationship,
  PermissionLevel permission,
});

/// In-memory stand-in for the Family API — no network, so tests never
/// create real families.
///
/// Behaves like a tiny backend by default: [families] is what `GET
/// /families` returns, and a create appends a new family with a
/// server-style numeric id. Set [fetchFamiliesImpl] / [createFamilyImpl] to
/// fail or delay instead. Every call is recorded.
class FakeFamilyRemoteDataSource implements FamilyRemoteDataSource {
  FakeFamilyRemoteDataSource([List<FamilyGroup>? families])
    : families = [...?families];

  final List<FamilyGroup> families;
  Future<List<FamilyGroup>> Function()? fetchFamiliesImpl;
  Future<FamilyGroup> Function(String name, GroupType type)? createFamilyImpl;

  /// What `GET /families/{id}/members` returns, by family ID. A family with
  /// no entry has no members.
  final Map<String, List<FamilyMember>> membersByFamily = {};
  Future<List<FamilyMember>> Function(String familyId)? fetchMembersImpl;

  int fetchCount = 0;
  final List<({String name, GroupType type})> createCalls = [];
  final List<String> fetchMembersCalls = [];
  int _nextId = 101;

  /// `GET /families/{id}` — defaults to the matching entry of [families].
  Future<FamilyGroup> Function(String familyId)? fetchFamilyImpl;
  final List<String> fetchFamilyCalls = [];

  /// `POST /families/{id}/invitations` — succeeds with an empty
  /// [SentInvitation] unless [inviteImpl] says otherwise.
  Future<SentInvitation> Function(InviteCall call)? inviteImpl;
  final List<InviteCall> inviteCalls = [];

  /// What `GET /family-invitations` returns.
  final List<FamilyInvitation> invitations = [];
  Future<List<FamilyInvitation>> Function()? fetchInvitationsImpl;
  int fetchInvitationsCount = 0;

  /// Accept/reject: by default the invitation leaves [invitations], as on
  /// the backend.
  Future<String?> Function(String invitationId)? acceptImpl;
  Future<String?> Function(String invitationId)? rejectImpl;
  final List<String> acceptCalls = [];
  final List<String> rejectCalls = [];

  @override
  Future<FamilyGroup> fetchFamily(String familyId) async {
    fetchFamilyCalls.add(familyId);
    if (fetchFamilyImpl != null) return fetchFamilyImpl!(familyId);
    return families.firstWhere((family) => family.id == familyId);
  }

  @override
  Future<SentInvitation> inviteMember({
    required String familyId,
    required String name,
    required String mobile,
    required FamilyRelationship relationship,
    required PermissionLevel permission,
  }) async {
    final call = (
      familyId: familyId,
      name: name,
      mobile: mobile,
      relationship: relationship,
      permission: permission,
    );
    inviteCalls.add(call);
    if (inviteImpl != null) return inviteImpl!(call);
    return const SentInvitation();
  }

  @override
  Future<List<FamilyInvitation>> fetchMyInvitations() async {
    fetchInvitationsCount++;
    if (fetchInvitationsImpl != null) return fetchInvitationsImpl!();
    return [...invitations];
  }

  @override
  Future<String?> acceptInvitation(String invitationId) async {
    acceptCalls.add(invitationId);
    if (acceptImpl != null) return acceptImpl!(invitationId);
    invitations.removeWhere((invitation) => invitation.id == invitationId);
    return null;
  }

  @override
  Future<String?> rejectInvitation(String invitationId) async {
    rejectCalls.add(invitationId);
    if (rejectImpl != null) return rejectImpl!(invitationId);
    invitations.removeWhere((invitation) => invitation.id == invitationId);
    return null;
  }

  // -------------------------------------------------------------------------
  // Management & Join Code (APIs 4, 10-21)
  // -------------------------------------------------------------------------

  /// Every management call, in order: `(method, args)`, e.g.
  /// `('removeMember', {'familyId': '12', 'memberId': '42'})`.
  final List<(String, Map<String, Object?>)> mutationCalls = [];

  /// Runs before every management call; throw from it to make the call
  /// fail, or await to delay it.
  Future<void> Function(String method)? beforeMutation;

  /// What `GET .../join-requests` returns, by family ID.
  final Map<String, List<FamilyMember>> joinRequestsByFamily = {};
  int fetchJoinRequestsCount = 0;

  /// What `GET .../join-code` returns, by family ID (missing → 404).
  final Map<String, JoinCodeInfo> joinCodes = {};
  int fetchJoinCodeCount = 0;

  /// Join Code → what `validate` returns (missing → 404).
  final Map<String, JoinCodePreview> validCodes = {};

  int _nextCode = 1;

  Future<void> _record(String method, Map<String, Object?> args) async {
    mutationCalls.add((method, args));
    if (beforeMutation != null) await beforeMutation!(method);
  }

  static Never _notFound() =>
      throw const ServerException('Not found.', statusCode: 404);

  @override
  Future<FamilyGroup?> updateFamily({
    required String familyId,
    String? name,
    GroupType? type,
  }) async {
    await _record('updateFamily', {
      'familyId': familyId,
      'name': name,
      'type': type,
    });
    final index = families.indexWhere((f) => f.id == familyId);
    if (index < 0) _notFound();
    final old = families[index];
    final updated = FamilyGroup(
      id: old.id,
      name: name ?? old.name,
      typeValue: type?.apiValue ?? old.typeValue,
      ownerId: old.ownerId,
      isOwner: old.isOwner,
      myPermission: old.myPermission,
      membersCount: old.membersCount,
    );
    families[index] = updated;
    return updated;
  }

  @override
  Future<String?> updateMemberPermission({
    required String familyId,
    required String memberId,
    required PermissionLevel permission,
  }) async {
    await _record('updateMemberPermission', {
      'familyId': familyId,
      'memberId': memberId,
      'permission': permission,
    });
    final list = membersByFamily[familyId] ?? [];
    final index = list.indexWhere((m) => m.id == memberId);
    if (index < 0) _notFound();
    final old = list[index];
    list[index] = FamilyMember(
      id: old.id,
      displayName: old.displayName,
      userId: old.userId,
      permissionValue: permission.apiValue,
      relationship: old.relationship,
      status: old.status,
      isOwner: old.isOwner,
    );
    return 'Permission updated.';
  }

  @override
  Future<String?> removeMember({
    required String familyId,
    required String memberId,
  }) async {
    await _record('removeMember', {
      'familyId': familyId,
      'memberId': memberId,
    });
    membersByFamily[familyId]?.removeWhere((m) => m.id == memberId);
    return null;
  }

  @override
  Future<String?> leaveFamily(String familyId) async {
    await _record('leaveFamily', {'familyId': familyId});
    families.removeWhere((f) => f.id == familyId);
    return null;
  }

  @override
  Future<String?> transferOwnership({
    required String familyId,
    required String memberId,
  }) async {
    await _record('transferOwnership', {
      'familyId': familyId,
      'memberId': memberId,
    });
    return null;
  }

  @override
  Future<JoinCodePreview> validateJoinCode(String joinCode) async {
    await _record('validateJoinCode', {'joinCode': joinCode});
    return validCodes[joinCode] ?? _notFound();
  }

  @override
  Future<String?> joinFamily({
    required String joinCode,
    required FamilyRelationship relationship,
  }) async {
    await _record('joinFamily', {
      'joinCode': joinCode,
      'relationship': relationship,
    });
    return null;
  }

  @override
  Future<List<FamilyMember>> fetchJoinRequests(String familyId) async {
    fetchJoinRequestsCount++;
    return [...?joinRequestsByFamily[familyId]];
  }

  @override
  Future<String?> approveJoinRequest({
    required String familyId,
    required String memberId,
  }) async {
    await _record('approveJoinRequest', {
      'familyId': familyId,
      'memberId': memberId,
    });
    final requests = joinRequestsByFamily[familyId] ?? [];
    final request = requests.where((r) => r.id == memberId).firstOrNull;
    if (request == null) _notFound();
    requests.remove(request);
    (membersByFamily[familyId] ??= []).add(request);
    return null;
  }

  @override
  Future<String?> rejectJoinRequest({
    required String familyId,
    required String memberId,
  }) async {
    await _record('rejectJoinRequest', {
      'familyId': familyId,
      'memberId': memberId,
    });
    joinRequestsByFamily[familyId]?.removeWhere((r) => r.id == memberId);
    return null;
  }

  @override
  Future<JoinCodeInfo> fetchJoinCode(String familyId) async {
    fetchJoinCodeCount++;
    return joinCodes[familyId] ?? _notFound();
  }

  @override
  Future<JoinCodeInfo?> regenerateJoinCode(String familyId) async {
    await _record('regenerateJoinCode', {'familyId': familyId});
    final code = JoinCodeInfo(
      code: 'NEWCODE${_nextCode++}',
      enabled: joinCodes[familyId]?.enabled ?? true,
    );
    joinCodes[familyId] = code;
    return code;
  }

  @override
  Future<JoinCodeInfo?> setJoinCodeEnabled({
    required String familyId,
    required bool enabled,
  }) async {
    await _record('setJoinCodeEnabled', {
      'familyId': familyId,
      'enabled': enabled,
    });
    final code = JoinCodeInfo(code: joinCodes[familyId]?.code, enabled: enabled);
    joinCodes[familyId] = code;
    return code;
  }

  @override
  Future<List<FamilyMember>> fetchMembers(String familyId) async {
    fetchMembersCalls.add(familyId);
    if (fetchMembersImpl != null) return fetchMembersImpl!(familyId);
    return [...?membersByFamily[familyId]];
  }

  @override
  Future<List<FamilyGroup>> fetchFamilies() async {
    fetchCount++;
    if (fetchFamiliesImpl != null) return fetchFamiliesImpl!();
    return [...families];
  }

  @override
  Future<FamilyGroup> createFamily({
    required String name,
    required GroupType type,
  }) async {
    createCalls.add((name: name, type: type));
    if (createFamilyImpl != null) return createFamilyImpl!(name, type);
    return addFamily(name, type);
  }

  /// What the backend does on a successful create.
  FamilyGroup addFamily(String name, GroupType type) {
    final family = FamilyGroup(
      id: '${_nextId++}',
      name: name,
      typeValue: type.apiValue,
      ownerId: '${testAuthUserComplete.id}',
      isOwner: true,
      myPermission: 'admin',
      membersCount: 1,
    );
    families.add(family);
    return family;
  }
}

/// Member Detail built from a route `extra` exactly as the app router does:
/// [MemberDetailArgs] from the dashboard, or a bare [FamilyMember].
Widget memberDetailFromExtra(Object? extra) => switch (extra) {
  MemberDetailArgs(:final familyId, :final member) => MemberDetailScreen(
    member: member,
    familyId: familyId,
  ),
  _ => MemberDetailScreen(member: extra as FamilyMember),
};

/// A session that is already signed in, so the family list loads.
class AuthenticatedSession extends AuthSessionController {
  @override
  AuthSessionState build() => const AuthSessionState(
    status: AuthSessionStatus.authenticated,
    user: testAuthUserComplete,
    isProfileComplete: true,
  );
}

/// Overrides for a signed-in user whose Family API is [remote].
List<Override> familyTestOverrides(
  FakeFamilyRemoteDataSource remote, {
  FakeAuthLocalStorage? local,
  bool authenticated = true,
}) => [
  familyRemoteDataSourceProvider.overrideWithValue(remote),
  authRemoteDataSourceProvider.overrideWithValue(FakeAuthRemoteDataSource()),
  authLocalStorageProvider.overrideWithValue(local ?? FakeAuthLocalStorage()),
  if (authenticated) authSessionProvider.overrideWith(AuthenticatedSession.new),
];
