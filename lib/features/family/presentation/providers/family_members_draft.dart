import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../data/family_remote_data_source.dart';
import '../../domain/family_invitation.dart';
import '../../domain/family_member.dart';

/// An invitation the backend confirmed during onboarding "Add Family
/// Members" (`POST /families/{id}/invitations` answered 2xx).
///
/// [mobile], [relationship] and [permission] are what was sent; [sent] is
/// what the backend answered with. There is no API to list a family's sent
/// invitations, so this list only covers this onboarding session.
class SentFamilyInvitation {
  const SentFamilyInvitation({
    required this.familyId,
    required this.mobile,
    required this.relationship,
    required this.permission,
    this.sent = const SentInvitation(),
  });

  final String familyId;

  /// E.164, e.g. `+919876543210`.
  final String mobile;
  final FamilyRelationship relationship;
  final PermissionLevel permission;
  final SentInvitation sent;

  /// The backend's status when it returned one, else null — never assumed.
  String? get statusLabel => sent.invitation?.statusLabel;
}

/// The invitations sent during this onboarding session, in send order.
/// Dropped whenever the signed-in user changes.
class SentInvitationsController extends Notifier<List<SentFamilyInvitation>> {
  @override
  List<SentFamilyInvitation> build() {
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    return const [];
  }

  void add(SentFamilyInvitation invitation) => state = [...state, invitation];
}

final sentInvitationsProvider =
    NotifierProvider<SentInvitationsController, List<SentFamilyInvitation>>(
      SentInvitationsController.new,
    );
