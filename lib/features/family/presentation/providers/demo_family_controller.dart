import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/storage/user_scoped_notifier.dart';
import '../../domain/family_member.dart';

/// Where a demo invitation stands. Only ever changed by the person holding
/// this device — no invitee exists.
enum DemoInvitationStatus {
  pending('Pending'),
  accepted('Accepted'),
  declined('Declined');

  const DemoInvitationStatus(this.label);
  final String label;

  static DemoInvitationStatus fromName(String? name) =>
      values.where((status) => status.name == name).firstOrNull ?? pending;
}

/// A local stand-in for a family invitation, created by the Invite Member
/// form in demo mode.
///
/// The backend has no invitation API, so nothing here is sent anywhere: no
/// SMS, no join code, no server record. An [accepted] invitation is shown on
/// the Family Dashboard as a member marked "Demo".
class DemoInvitation {
  const DemoInvitation({
    required this.id,
    required this.familyId,
    required this.mobileNumber,
    required this.permission,
    required this.createdAt,
    this.name,
    this.relationship,
    this.status = DemoInvitationStatus.pending,
  });

  /// Prefix of [memberId], which is how a demo member is told apart from a
  /// backend member.
  static const String memberIdPrefix = 'demo-';

  final String id;

  /// The real backend family this demo invitation is attached to.
  final String familyId;
  final String? name;

  /// Digits only.
  final String mobileNumber;
  final String? relationship;
  final PermissionLevel permission;
  final DemoInvitationStatus status;
  final DateTime createdAt;

  String get memberId => '$memberIdPrefix$id';

  String get displayName {
    final name = this.name?.trim() ?? '';
    return name.isEmpty ? 'Invited member' : name;
  }

  /// Last four digits only — the roster never shows a full number.
  String get maskedMobile {
    final tail = mobileNumber.length <= 4
        ? mobileNumber
        : mobileNumber.substring(mobileNumber.length - 4);
    return '•••• $tail';
  }

  /// How this invitation appears in a members list once accepted.
  FamilyMember toMember() => FamilyMember(
    id: memberId,
    displayName: displayName,
    relationship: relationship,
    permissionValue: _apiValue(permission),
    status: 'active',
    mobileNumber: mobileNumber,
    joinedAt: createdAt,
  );

  DemoInvitation copyWith({
    DemoInvitationStatus? status,
    PermissionLevel? permission,
  }) => DemoInvitation(
    id: id,
    familyId: familyId,
    name: name,
    mobileNumber: mobileNumber,
    relationship: relationship,
    permission: permission ?? this.permission,
    status: status ?? this.status,
    createdAt: createdAt,
  );

  static String _apiValue(PermissionLevel level) => switch (level) {
    PermissionLevel.view => 'view',
    PermissionLevel.admin => 'admin',
    PermissionLevel.emergencyOnly => 'emergency_only',
  };

  Map<String, dynamic> toJson() => {
    'id': id,
    'family_id': familyId,
    'name': name,
    'mobile': mobileNumber,
    'relationship': relationship,
    'permission': _apiValue(permission),
    'status': status.name,
    'created_at': createdAt.toIso8601String(),
  };

  /// Null for an entry that can't be read back.
  static DemoInvitation? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final familyId = json['family_id'];
    final mobile = json['mobile'];
    if (id is! String || familyId is! String || mobile is! String) return null;
    return DemoInvitation(
      id: id,
      familyId: familyId,
      name: json['name'] as String?,
      mobileNumber: mobile,
      relationship: json['relationship'] as String?,
      permission:
          PermissionLevel.fromApiValue(json['permission'] as String?) ??
          PermissionLevel.view,
      status: DemoInvitationStatus.fromName(json['status'] as String?),
      createdAt:
          DateTime.tryParse(json['created_at'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// Why [DemoFamilyController.invite] refused.
enum DemoInviteError { duplicate }

/// On-device demo invitations and demo members, layered on top of the real
/// families from `familyProvider`.
///
/// Kept completely apart from backend data: it never calls the Family API,
/// and backend families/members are never modified. Removing the demo layer
/// (Settings → Reset demo data) leaves the account exactly as the server has
/// it.
class DemoFamilyController extends UserScopedNotifier<List<DemoInvitation>> {
  @override
  String get storageName => 'demo_family';

  @override
  List<DemoInvitation> get initial => const [];

  @override
  List<DemoInvitation> fromJson(Map<String, dynamic> json) => [
    for (final item in (json['invitations'] as List? ?? const []))
      ?DemoInvitation.tryFromJson(item),
  ];

  @override
  Map<String, dynamic> toJson(List<DemoInvitation> value) => {
    'invitations': [for (final invitation in value) invitation.toJson()],
  };

  /// Adds a pending demo invitation. [existingNumbers] are the digits of
  /// numbers already in the family (backend members, the user's own), so the
  /// same person can't be added twice.
  DemoInviteError? invite({
    required String familyId,
    required String mobileNumber,
    required PermissionLevel permission,
    String? name,
    String? relationship,
    Iterable<String> existingNumbers = const [],
  }) {
    final digits = normalizeMobile(mobileNumber);
    final taken = {
      for (final number in existingNumbers) normalizeMobile(number),
      for (final invitation in forFamily(familyId))
        normalizeMobile(invitation.mobileNumber),
    };
    if (taken.contains(digits)) return DemoInviteError.duplicate;

    final trimmedName = name?.trim() ?? '';
    commit([
      ...state,
      DemoInvitation(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        familyId: familyId,
        name: trimmedName.isEmpty ? null : trimmedName,
        mobileNumber: digits,
        relationship: relationship,
        permission: permission,
        createdAt: DateTime.now(),
      ),
    ]);
    return null;
  }

  void setStatus(String id, DemoInvitationStatus status) => commit([
    for (final invitation in state)
      invitation.id == id ? invitation.copyWith(status: status) : invitation,
  ]);

  void setPermission(String id, PermissionLevel permission) => commit([
    for (final invitation in state)
      invitation.id == id
          ? invitation.copyWith(permission: permission)
          : invitation,
  ]);

  /// Cancels a pending invitation or removes a demo member.
  void remove(String id) =>
      commit(state.where((invitation) => invitation.id != id).toList());

  List<DemoInvitation> forFamily(String familyId) =>
      state.where((invitation) => invitation.familyId == familyId).toList();
}

/// Compares numbers by their last ten digits, so "+91 98765 43210" and
/// "9876543210" are the same person.
String normalizeMobile(String value) {
  final digits = value.replaceAll(RegExp(r'\D'), '');
  return digits.length > 10 ? digits.substring(digits.length - 10) : digits;
}

final demoFamilyProvider =
    NotifierProvider<DemoFamilyController, List<DemoInvitation>>(
      DemoFamilyController.new,
    );

extension DemoInvitationList on List<DemoInvitation> {
  /// Accepted demo invitations of [familyId], shown as members.
  List<DemoInvitation> membersOf(String familyId) => [
    for (final invitation in this)
      if (invitation.familyId == familyId &&
          invitation.status == DemoInvitationStatus.accepted)
        invitation,
  ];

  /// Pending or declined demo invitations of [familyId].
  List<DemoInvitation> openOf(String familyId) => [
    for (final invitation in this)
      if (invitation.familyId == familyId &&
          invitation.status != DemoInvitationStatus.accepted)
        invitation,
  ];

  DemoInvitation? byMemberId(String memberId) =>
      where((invitation) => invitation.memberId == memberId).firstOrNull;
}
