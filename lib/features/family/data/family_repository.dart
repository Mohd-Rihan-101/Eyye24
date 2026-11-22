import '../domain/family_group.dart';
import '../domain/family_invitation.dart';
import '../domain/family_join_code.dart';
import '../domain/family_member.dart';
import 'family_remote_data_source.dart';

/// Single entry point the presentation layer uses for families —
/// controllers never call [FamilyRemoteDataSource] directly. The backend is
/// the only source of truth: nothing is cached or created locally.
class FamilyRepository {
  FamilyRepository(this._remote);

  final FamilyRemoteDataSource _remote;

  Future<List<FamilyGroup>> fetchFamilies() => _remote.fetchFamilies();

  Future<FamilyGroup> fetchFamily(String familyId) =>
      _remote.fetchFamily(familyId);

  Future<FamilyGroup> createFamily({
    required String name,
    required GroupType type,
  }) => _remote.createFamily(name: name, type: type);

  Future<List<FamilyMember>> fetchMembers(String familyId) =>
      _remote.fetchMembers(familyId);

  Future<SentInvitation> inviteMember({
    required String familyId,
    required String name,
    required String mobile,
    required FamilyRelationship relationship,
    required PermissionLevel permission,
  }) => _remote.inviteMember(
    familyId: familyId,
    name: name.trim(),
    mobile: mobile,
    relationship: relationship,
    permission: permission,
  );

  Future<List<FamilyInvitation>> fetchMyInvitations() =>
      _remote.fetchMyInvitations();

  Future<String?> acceptInvitation(String invitationId) =>
      _remote.acceptInvitation(invitationId);

  Future<String?> rejectInvitation(String invitationId) =>
      _remote.rejectInvitation(invitationId);

  Future<FamilyGroup?> updateFamily({
    required String familyId,
    String? name,
    GroupType? type,
  }) => _remote.updateFamily(familyId: familyId, name: name, type: type);

  Future<String?> updateMemberPermission({
    required String familyId,
    required String memberId,
    required PermissionLevel permission,
  }) => _remote.updateMemberPermission(
    familyId: familyId,
    memberId: memberId,
    permission: permission,
  );

  Future<String?> removeMember({
    required String familyId,
    required String memberId,
  }) => _remote.removeMember(familyId: familyId, memberId: memberId);

  Future<String?> leaveFamily(String familyId) =>
      _remote.leaveFamily(familyId);

  Future<String?> transferOwnership({
    required String familyId,
    required String memberId,
  }) => _remote.transferOwnership(familyId: familyId, memberId: memberId);

  Future<JoinCodePreview> validateJoinCode(String joinCode) =>
      _remote.validateJoinCode(joinCode);

  Future<String?> joinFamily({
    required String joinCode,
    required FamilyRelationship relationship,
  }) => _remote.joinFamily(joinCode: joinCode, relationship: relationship);

  Future<List<FamilyMember>> fetchJoinRequests(String familyId) =>
      _remote.fetchJoinRequests(familyId);

  Future<String?> approveJoinRequest({
    required String familyId,
    required String memberId,
  }) => _remote.approveJoinRequest(familyId: familyId, memberId: memberId);

  Future<String?> rejectJoinRequest({
    required String familyId,
    required String memberId,
  }) => _remote.rejectJoinRequest(familyId: familyId, memberId: memberId);

  Future<JoinCodeInfo> fetchJoinCode(String familyId) =>
      _remote.fetchJoinCode(familyId);

  Future<JoinCodeInfo?> regenerateJoinCode(String familyId) =>
      _remote.regenerateJoinCode(familyId);

  Future<JoinCodeInfo?> setJoinCodeEnabled({
    required String familyId,
    required bool enabled,
  }) => _remote.setJoinCodeEnabled(familyId: familyId, enabled: enabled);
}
