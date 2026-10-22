import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../domain/family_group.dart';
import '../../domain/family_invitation.dart';
import '../../domain/family_join_code.dart';
import '../../domain/family_member.dart';
import '../utils/family_errors.dart';
import 'family_controller.dart';
import 'family_providers.dart';

// ---------------------------------------------------------------------------
// The signed-in user's role in one family
// ---------------------------------------------------------------------------

/// What the backend says about the signed-in user in one family: `is_owner`
/// and `my_permission` from `GET /families`, else their own row in
/// `GET /families/{id}/members`.
///
/// This only decides which actions are OFFERED. The backend is the
/// authority: every action is still sent, and a `403` is shown as such.
/// When the role is unknown, actions are offered rather than hidden.
class FamilyRole {
  const FamilyRole({this.isOwner, this.isAdmin});

  factory FamilyRole.of(FamilyGroup group, {List<FamilyMember>? members}) {
    final me = members?.where((m) => m.isCurrentUser).firstOrNull;
    final permission =
        PermissionLevel.fromApiValue(group.myPermission) ??
        me?.permissionLevel;
    return FamilyRole(
      isOwner: group.isOwner ?? me?.isOwner,
      isAdmin: permission == null ? null : permission == PermissionLevel.admin,
    );
  }

  final bool? isOwner;
  final bool? isAdmin;

  /// Owner/Admin actions: hidden only when the backend says the user is
  /// neither.
  bool get mayManage => isOwner != false || isAdmin != false;

  /// Owner-only actions (transfer ownership).
  bool get mayTransferOwnership => isOwner != false;

  /// The documented rule: the Owner cannot leave before transferring
  /// ownership.
  bool get mustTransferBeforeLeaving => isOwner == true;
}

// ---------------------------------------------------------------------------
// Reads (Owner/Admin)
// ---------------------------------------------------------------------------

/// Pending join requests of one family, from
/// `GET /families/{id}/join-requests`. Auto-disposed and keyed by family, so
/// each visit fetches fresh data; never retried automatically; a 401 clears
/// the session.
final joinRequestsProvider = FutureProvider.autoDispose
    .family<List<FamilyMember>, String>((ref, familyId) async {
      try {
        return await ref
            .watch(familyRepositoryProvider)
            .fetchJoinRequests(familyId);
      } catch (e) {
        await expireFamilySessionIfUnauthenticated(ref, e);
        rethrow;
      }
    }, retry: (_, _) => null);

/// One family's Join Code, from `GET /families/{id}/join-code`.
final joinCodeProvider = FutureProvider.autoDispose
    .family<JoinCodeInfo, String>((ref, familyId) async {
      try {
        return await ref.watch(familyRepositoryProvider).fetchJoinCode(familyId);
      } catch (e) {
        await expireFamilySessionIfUnauthenticated(ref, e);
        rethrow;
      }
    }, retry: (_, _) => null);

// ---------------------------------------------------------------------------
// Mutations
// ---------------------------------------------------------------------------

enum FamilyActionOutcome {
  /// The backend confirmed it (2xx).
  done,

  /// Local validation failed (or nothing changed); no request was sent.
  invalid,

  /// The request failed; [FamilyActionResult.message] explains.
  failed,

  /// `401`: the session has been cleared.
  sessionExpired,

  /// The same action is already in flight; this tap was ignored.
  busy,
}

class FamilyActionResult {
  const FamilyActionResult(
    this.outcome, {
    this.message,
    this.statusCode,
    this.fieldErrors = const {},
  });

  final FamilyActionOutcome outcome;

  /// The backend's own message on success, or the error text otherwise.
  final String? message;

  /// The HTTP status of a failure, when the backend answered.
  final int? statusCode;

  /// Per-field `422` errors keyed by API field.
  final Map<String, String> fieldErrors;

  bool get isDone => outcome == FamilyActionOutcome.done;
}

class FamilyActionState {
  const FamilyActionState({this.inFlight = const {}});

  /// Keys of the actions currently being sent (see [FamilyActionKeys]).
  final Set<String> inFlight;

  bool isBusy(String key) => inFlight.contains(key);
}

/// Keys for [FamilyActionState.inFlight], so a screen can show progress for
/// exactly the action it started.
abstract final class FamilyActionKeys {
  static String update(String familyId) => 'update:$familyId';
  static String permission(String familyId, String memberId) =>
      'permission:$familyId:$memberId';
  static String remove(String familyId, String memberId) =>
      'remove:$familyId:$memberId';
  static String leave(String familyId) => 'leave:$familyId';
  static String transfer(String familyId) => 'transfer:$familyId';
  static String joinRequest(String familyId, String memberId) =>
      'join-request:$familyId:$memberId';
  static String joinCode(String familyId) => 'join-code:$familyId';
}

const _ownerOrAdmin =
    'Only the owner or an admin of this Safe Circle can do this.';

/// Owner/Admin and member actions on a family. Each sends exactly one
/// request per tap and is never retried automatically (a repeat could
/// remove, approve or regenerate twice). After the backend answers — with
/// success, or with 404/409 (already gone / already done) — the affected
/// data is fetched again, so screens always show the server's state.
class FamilyActionController extends Notifier<FamilyActionState> {
  @override
  FamilyActionState build() {
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    return const FamilyActionState();
  }

  /// `PATCH /families/{id}` with only the fields that changed from
  /// [current].
  Future<FamilyActionResult> updateFamily({
    required FamilyGroup current,
    required String name,
    required GroupType? type,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      return Future.value(
        const FamilyActionResult(
          FamilyActionOutcome.invalid,
          fieldErrors: {'name': 'Enter a family/group name'},
        ),
      );
    }
    final newName = trimmed == current.name ? null : trimmed;
    final newType = type == null || type == current.type ? null : type;
    if (newName == null && newType == null) {
      return Future.value(
        const FamilyActionResult(
          FamilyActionOutcome.invalid,
          message: 'Nothing has changed.',
        ),
      );
    }
    final familyId = current.id;
    return _run(
      FamilyActionKeys.update(familyId),
      () async {
        await ref
            .read(familyRepositoryProvider)
            .updateFamily(familyId: familyId, name: newName, type: newType);
        return null;
      },
      fallback: 'Could not update this Safe Circle. Please try again.',
      statusDefaults: const {
        403: 'Only the owner or an admin can edit this Safe Circle.',
        404: 'This Safe Circle could not be found.',
      },
      fields: const ['name', 'type'],
      refresh: () => _refreshFamily(familyId),
    );
  }

  /// `PATCH /families/{id}/members/{memberId}` `{permission}`.
  Future<FamilyActionResult> updateMemberPermission({
    required String familyId,
    required FamilyMember member,
    required PermissionLevel permission,
  }) {
    if (member.permissionLevel == permission) {
      return Future.value(
        const FamilyActionResult(
          FamilyActionOutcome.invalid,
          message: 'This member already has that permission.',
        ),
      );
    }
    return _run(
      FamilyActionKeys.permission(familyId, member.id),
      () => ref
          .read(familyRepositoryProvider)
          .updateMemberPermission(
            familyId: familyId,
            memberId: member.id,
            permission: permission,
          ),
      fallback: 'Could not change the permission. Please try again.',
      statusDefaults: const {
        403: _ownerOrAdmin,
        404: 'This member is no longer in this Safe Circle.',
        409: "The owner's permission can't be changed this way.",
      },
      fields: const ['permission'],
      refresh: () => _refreshMembers(familyId),
    );
  }

  /// `DELETE /families/{id}/members/{memberId}`.
  Future<FamilyActionResult> removeMember({
    required String familyId,
    required FamilyMember member,
  }) => _run(
    FamilyActionKeys.remove(familyId, member.id),
    () => ref
        .read(familyRepositoryProvider)
        .removeMember(familyId: familyId, memberId: member.id),
    fallback: 'Could not remove this member. Please try again.',
    statusDefaults: const {
      403: _ownerOrAdmin,
      404: 'This member is no longer in this Safe Circle.',
      409: 'The owner cannot be removed.',
    },
    unknownNote: 'They may still have been removed — refresh to check.',
    refresh: () => _refreshMembers(familyId),
  );

  /// `POST /families/{id}/leave`. The Owner must transfer ownership first;
  /// the backend enforces that too.
  Future<FamilyActionResult> leaveFamily(FamilyGroup group, FamilyRole role) {
    if (role.mustTransferBeforeLeaving) {
      return Future.value(
        const FamilyActionResult(
          FamilyActionOutcome.invalid,
          message:
              'You are the owner. Transfer ownership to another active '
              'member before leaving this Safe Circle.',
        ),
      );
    }
    final familyId = group.id;
    return _run(
      FamilyActionKeys.leave(familyId),
      () => ref.read(familyRepositoryProvider).leaveFamily(familyId),
      fallback: 'Could not leave this Safe Circle. Please try again.',
      statusDefaults: const {
        403:
            'The owner cannot leave. Transfer ownership to another member '
            'first.',
        404: 'You are no longer a member of this Safe Circle.',
        409:
            'The owner cannot leave. Transfer ownership to another member '
            'first.',
      },
      unknownNote: 'You may still have left — refresh to check.',
      refresh: () => _refreshFamily(familyId),
    );
  }

  /// `POST /families/{id}/transfer-ownership` `{member_id}` (Owner only).
  Future<FamilyActionResult> transferOwnership({
    required String familyId,
    required FamilyMember member,
  }) {
    if (member.isCurrentUser || member.isOwner) {
      return Future.value(
        const FamilyActionResult(
          FamilyActionOutcome.invalid,
          message: 'Choose another active member to become the owner.',
        ),
      );
    }
    return _run(
      FamilyActionKeys.transfer(familyId),
      () => ref
          .read(familyRepositoryProvider)
          .transferOwnership(familyId: familyId, memberId: member.id),
      fallback: 'Could not transfer ownership. Please try again.',
      statusDefaults: const {
        403: 'Only the current owner can transfer ownership.',
        404: 'This member is no longer in this Safe Circle.',
        409: 'Ownership can only be given to an active member.',
      },
      fields: const ['member_id'],
      unknownNote: 'Ownership may still have changed — refresh to check.',
      refresh: () => _refreshMembers(familyId),
    );
  }

  /// `POST /families/{id}/join-requests/{memberId}/approve|reject`.
  Future<FamilyActionResult> respondToJoinRequest({
    required String familyId,
    required FamilyMember request,
    required bool approve,
  }) {
    final repository = ref.read(familyRepositoryProvider);
    final verb = approve ? 'approve' : 'reject';
    return _run(
      FamilyActionKeys.joinRequest(familyId, request.id),
      () => approve
          ? repository.approveJoinRequest(
              familyId: familyId,
              memberId: request.id,
            )
          : repository.rejectJoinRequest(
              familyId: familyId,
              memberId: request.id,
            ),
      fallback: 'Could not $verb this request. Please try again.',
      statusDefaults: const {
        403: _ownerOrAdmin,
        404: 'This join request no longer exists.',
        409: 'This join request has already been handled.',
      },
      unknownNote: 'It may still have been ${verb}d — refresh to check.',
      refresh: () {
        ref.invalidate(joinRequestsProvider(familyId));
        if (approve) _refreshMembers(familyId);
      },
    );
  }

  /// `POST /families/{id}/join-code/regenerate`. The old code stops working.
  Future<FamilyActionResult> regenerateJoinCode(String familyId) => _run(
    FamilyActionKeys.joinCode(familyId),
    () async {
      await ref.read(familyRepositoryProvider).regenerateJoinCode(familyId);
      return null;
    },
    fallback: 'Could not generate a new Join Code. Please try again.',
    statusDefaults: const {403: _ownerOrAdmin},
    unknownNote: 'A new code may still have been issued — refresh to check.',
    refresh: () => _refreshJoinCode(familyId),
  );

  /// `PATCH /families/{id}/join-code` `{enabled}`.
  Future<FamilyActionResult> setJoinCodeEnabled({
    required String familyId,
    required bool enabled,
  }) => _run(
    FamilyActionKeys.joinCode(familyId),
    () async {
      await ref
          .read(familyRepositoryProvider)
          .setJoinCodeEnabled(familyId: familyId, enabled: enabled);
      return null;
    },
    fallback:
        'Could not ${enabled ? 'enable' : 'disable'} the Join Code. Please '
        'try again.',
    statusDefaults: const {403: _ownerOrAdmin},
    fields: const ['enabled'],
    refresh: () => _refreshJoinCode(familyId),
  );

  // -------------------------------------------------------------------------

  void _refreshFamilies() {
    // Not awaited: the action is confirmed whatever the refresh does, and
    // the Safe Circle list shows its own refresh errors.
    ref.read(familyProvider.notifier).loadFamilies();
  }

  void _refreshFamily(String familyId) {
    ref.invalidate(familyDetailProvider(familyId));
    ref.invalidate(familyMembersProvider(familyId));
    _refreshFamilies();
  }

  /// Member changes can alter the count, `my_permission` and `is_owner`.
  void _refreshMembers(String familyId) => _refreshFamily(familyId);

  void _refreshJoinCode(String familyId) {
    ref.invalidate(joinCodeProvider(familyId));
    // `GET /families` may carry `join_code` / `join_code_enabled` too.
    _refreshFamilies();
  }

  Future<FamilyActionResult> _run(
    String key,
    Future<String?> Function() call, {
    required String fallback,
    required void Function() refresh,
    Map<int, String> statusDefaults = const {},
    List<String> fields = const [],
    String unknownNote = 'It may still have been applied — refresh to check.',
  }) async {
    if (state.inFlight.contains(key)) {
      return const FamilyActionResult(FamilyActionOutcome.busy);
    }
    state = FamilyActionState(inFlight: {...state.inFlight, key});
    try {
      final message = await call();
      if (!ref.mounted) {
        return FamilyActionResult(FamilyActionOutcome.done, message: message);
      }
      _finish(key);
      refresh();
      return FamilyActionResult(FamilyActionOutcome.done, message: message);
    } catch (e) {
      if (!ref.mounted) {
        return const FamilyActionResult(FamilyActionOutcome.failed);
      }
      _finish(key);
      if (await expireFamilySessionIfUnauthenticated(ref, e)) {
        return const FamilyActionResult(FamilyActionOutcome.sessionExpired);
      }
      if (!ref.mounted) {
        return const FamilyActionResult(FamilyActionOutcome.failed);
      }
      final status = familyErrorStatus(e);
      final fieldErrors = {
        if (e is ValidationException)
          for (final field in fields)
            if (e.fieldErrors[field] case [final first, ...]) field: first,
      };
      var message = describeFamilyError(
        e,
        fallback: fallback,
        statusDefaults: statusDefaults,
      );
      if (isFamilyOutcomeUnknown(e)) message = '$message $unknownNote';
      // The backend answered about this item: show its current state.
      if (status == 404 || status == 409) refresh();
      return FamilyActionResult(
        FamilyActionOutcome.failed,
        message: message,
        statusCode: status,
        fieldErrors: fieldErrors,
      );
    }
  }

  void _finish(String key) {
    state = FamilyActionState(inFlight: {...state.inFlight}..remove(key));
  }
}

final familyActionProvider =
    NotifierProvider<FamilyActionController, FamilyActionState>(
      FamilyActionController.new,
    );

// ---------------------------------------------------------------------------
// Joining with a Join Code
// ---------------------------------------------------------------------------

enum JoinFamilyStep {
  /// Typing the code.
  enterCode,

  /// `POST /families/join-code/validate` in flight.
  validating,

  /// The code is valid; [JoinFamilyState.preview] shows the family. The
  /// user is NOT a member.
  preview,

  /// `POST /families/join` in flight.
  submitting,

  /// The join request was created; it waits for Owner/Admin approval.
  submitted,
}

class JoinFamilyState {
  const JoinFamilyState({
    this.step = JoinFamilyStep.enterCode,
    this.code,
    this.preview,
    this.error,
    this.fieldErrors = const {},
    this.message,
  });

  final JoinFamilyStep step;

  /// The normalised code that [preview] belongs to.
  final String? code;
  final JoinCodePreview? preview;

  /// Form-level error.
  final String? error;

  /// `join_code` / `relationship`.
  final Map<String, String> fieldErrors;

  /// The backend's message after a successful submit.
  final String? message;

  bool get isBusy =>
      step == JoinFamilyStep.validating || step == JoinFamilyStep.submitting;
}

/// Join Code → Validate → Submit Join Request. Membership only becomes
/// active after an Owner/Admin approves, so nothing here adds a family to
/// the user's list.
class JoinFamilyController extends Notifier<JoinFamilyState> {
  @override
  JoinFamilyState build() {
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    return const JoinFamilyState();
  }

  /// The code was edited: any preview belonged to the old code.
  void codeChanged() {
    if (state.isBusy || state.step == JoinFamilyStep.submitted) return;
    if (state.step == JoinFamilyStep.enterCode &&
        state.error == null &&
        state.fieldErrors.isEmpty) {
      return;
    }
    state = const JoinFamilyState();
  }

  /// Starts over with a new code (after a submitted request).
  void reset() => state = const JoinFamilyState();

  /// `POST /families/join-code/validate`. Does not join.
  Future<bool> validate(String input) async {
    if (state.isBusy) return false;
    final code = normalizeJoinCode(input);
    if (code.isEmpty) {
      state = const JoinFamilyState(
        fieldErrors: {'join_code': 'Enter a Join Code'},
      );
      return false;
    }
    state = JoinFamilyState(step: JoinFamilyStep.validating, code: code);
    try {
      final preview = await ref
          .read(familyRepositoryProvider)
          .validateJoinCode(code);
      if (!ref.mounted) return false;
      state = JoinFamilyState(
        step: JoinFamilyStep.preview,
        code: code,
        preview: preview,
      );
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      if (await expireFamilySessionIfUnauthenticated(ref, e)) return false;
      if (!ref.mounted) return false;
      final codeError = e is ValidationException
          ? e.fieldErrors['join_code']?.firstOrNull
          : null;
      final message = describeFamilyError(
        e,
        fallback: 'Could not check this Join Code. Please try again.',
        statusDefaults: const {
          404: 'This Join Code is not valid. Check it and try again.',
          403: 'This Join Code is not accepting requests right now.',
          409: 'You are already a member of this Safe Circle.',
        },
      );
      state = JoinFamilyState(
        code: code,
        fieldErrors: codeError == null ? const {} : {'join_code': codeError},
        error: codeError == null ? message : null,
      );
      return false;
    }
  }

  /// `POST /families/join` with the validated code.
  Future<bool> submit(FamilyRelationship? relationship) async {
    final code = state.code;
    final preview = state.preview;
    if (state.step != JoinFamilyStep.preview || code == null) return false;
    if (relationship == null) {
      state = JoinFamilyState(
        step: JoinFamilyStep.preview,
        code: code,
        preview: preview,
        fieldErrors: const {'relationship': 'Select a relationship'},
      );
      return false;
    }
    state = JoinFamilyState(
      step: JoinFamilyStep.submitting,
      code: code,
      preview: preview,
    );
    try {
      final message = await ref
          .read(familyRepositoryProvider)
          .joinFamily(joinCode: code, relationship: relationship);
      if (!ref.mounted) return true;
      state = JoinFamilyState(
        step: JoinFamilyStep.submitted,
        code: code,
        preview: preview,
        message: message,
      );
      return true;
    } catch (e) {
      if (!ref.mounted) return false;
      if (await expireFamilySessionIfUnauthenticated(ref, e)) return false;
      if (!ref.mounted) return false;
      final fieldErrors = {
        if (e is ValidationException)
          for (final field in const ['join_code', 'relationship'])
            if (e.fieldErrors[field] case [final first, ...]) field: first,
      };
      var message = describeFamilyError(
        e,
        fallback: 'Could not send your join request. Please try again.',
        statusDefaults: const {
          404: 'This Join Code is no longer valid. It may have been changed.',
          403: 'This Join Code is not accepting requests right now.',
          409:
              'You already have a pending request for, or are a member of, '
              'this Safe Circle.',
        },
      );
      if (isFamilyOutcomeUnknown(e)) {
        message =
            '$message Your request may still have been sent — check with '
            'the family owner before sending it again.';
      }
      state = JoinFamilyState(
        step: JoinFamilyStep.preview,
        code: code,
        preview: preview,
        fieldErrors: fieldErrors,
        error: fieldErrors.isEmpty ? message : null,
      );
      return false;
    }
  }
}

final joinFamilyProvider =
    NotifierProvider.autoDispose<JoinFamilyController, JoinFamilyState>(
      JoinFamilyController.new,
    );
