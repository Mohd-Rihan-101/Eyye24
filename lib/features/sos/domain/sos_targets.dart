import '../../family/domain/family_group.dart';

/// The text sent with every one-tap SOS. The SOS API accepts an alert with
/// no message (FCM-apis.txt API 10), but a fixed, plain text makes the
/// receiver's alert screen clear. Never user input.
const String sosDefaultMessage = 'Need emergency help';

/// Which of the user's Safe Circles a one-tap SOS goes to.
class SosTargets {
  const SosTargets({required this.send, required this.alone});

  /// One `POST /families/{id}/sos` each.
  final List<FamilyGroup> send;

  /// Circles where the server says the user is the only member: an alert
  /// there would reach nobody, so it is not sent (and the screen says so).
  final List<FamilyGroup> alone;

  bool get hasNoCircle => send.isEmpty && alone.isEmpty;
}

/// THE MULTI-CIRCLE RULE (docs/ONE_TAP_SOS_AND_SINGLE_CIRCLE.md, for the
/// team lead to confirm). Change it here only.
///
/// A user creates at most one Safe Circle, but may belong to more (circles
/// they were invited to, or older test accounts): the SOS goes to EVERY
/// circle they belong to, one request per circle.
///
/// A circle whose `members_count` is known and at most 1 is skipped: that
/// count includes the user (ASSUMPTION, to be confirmed by the backend),
/// so nobody else would be alerted. An unknown count is never a reason to
/// skip a circle.
SosTargets sosTargetsFor(List<FamilyGroup> circles) {
  final send = <FamilyGroup>[];
  final alone = <FamilyGroup>[];
  final seen = <String>{};
  for (final circle in circles) {
    if (!seen.add(circle.id)) continue;
    final count = circle.membersCount;
    (count != null && count <= 1 ? alone : send).add(circle);
  }
  return SosTargets(send: send, alone: alone);
}
