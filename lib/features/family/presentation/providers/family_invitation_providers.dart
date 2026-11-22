import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_error_mapper.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../data/family_remote_data_source.dart';
import '../../domain/family_invitation.dart';
import '../../domain/family_member.dart';
import '../utils/family_errors.dart';
import 'family_controller.dart';
import 'family_providers.dart';

Future<bool> _expireIfUnauthenticated(Ref ref, Object error) =>
    expireFamilySessionIfUnauthenticated(ref, error);

/// [describeAuthError] for the invitation endpoints, with a specific default
/// for each documented status when the backend sent no message of its own.
String describeInvitationError(Object error, {required String fallback}) =>
    describeFamilyError(
      error,
      fallback: fallback,
      statusDefaults: const {
        403: 'You do not have permission to do this in this Safe Circle.',
        404: 'This invitation or Safe Circle could not be found.',
        409: 'This invitation has already been handled.',
        410: 'This invitation has expired.',
      },
    );

int? _statusOf(Object error) => familyErrorStatus(error);

bool _hasNoBackendMessage(Object error) => hasNoBackendMessage(error);

bool _outcomeUnknown(Object error) => isFamilyOutcomeUnknown(error);

// ---------------------------------------------------------------------------
// Sending an invitation
// ---------------------------------------------------------------------------

enum InviteOutcome {
  /// The backend created the invitation (2xx).
  sent,

  /// Local validation failed; no request was sent.
  invalid,

  /// The request failed; [FamilyInviteState] explains why.
  failed,

  /// The server rejected the token (401); the session has been cleared.
  sessionExpired,

  /// A send is already in flight; this tap was ignored.
  busy,
}

class InviteResult {
  const InviteResult(this.outcome, {this.sent, this.mobile});

  final InviteOutcome outcome;

  /// Set only for [InviteOutcome.sent].
  final SentInvitation? sent;

  /// The E.164 number that was sent, for [InviteOutcome.sent].
  final String? mobile;
}

class FamilyInviteState {
  const FamilyInviteState({
    this.isSending = false,
    this.error,
    this.fieldErrors = const {},
  });

  final bool isSending;

  /// Form-level error (permission, conflict, network, server...).
  final String? error;

  /// Per-field errors keyed by API field: `name`, `mobile`, `relationship`,
  /// `permission`.
  final Map<String, String> fieldErrors;
}

/// Sends `POST /families/{id}/invitations` for the Invite Member and the
/// onboarding Add Family Member forms. Exactly one request per tap, never
/// retried automatically (a repeat could send a second SMS).
class FamilyInviteController extends Notifier<FamilyInviteState> {
  @override
  FamilyInviteState build() => const FamilyInviteState();

  /// Clears errors (the form was edited).
  void clearErrors() {
    if (state.error == null && state.fieldErrors.isEmpty) return;
    state = FamilyInviteState(isSending: state.isSending);
  }

  Future<InviteResult> send({
    required String? familyId,
    required String name,
    required String mobile,
    required FamilyRelationship? relationship,
    required PermissionLevel? permission,
  }) async {
    if (state.isSending) return const InviteResult(InviteOutcome.busy);

    final trimmedName = name.trim();
    final e164 = toE164Mobile(mobile);
    final fieldErrors = {
      if (trimmedName.isEmpty) 'name': "Enter the member's name",
      if (mobile.trim().isEmpty)
        'mobile': 'Enter a mobile number'
      else if (e164 == null)
        'mobile': 'Enter a valid mobile number',
      if (relationship == null) 'relationship': 'Select a relationship',
      if (permission == null) 'permission': 'Select a permission level',
    };
    if (familyId == null) {
      state = const FamilyInviteState(
        error: 'Create a Safe Circle before adding members.',
      );
      return const InviteResult(InviteOutcome.invalid);
    }
    if (fieldErrors.isNotEmpty) {
      state = FamilyInviteState(fieldErrors: fieldErrors);
      return const InviteResult(InviteOutcome.invalid);
    }
    final ownMobile = ref.read(authSessionProvider).user?.mobile;
    if (ownMobile != null && toE164Mobile(ownMobile) == e164) {
      state = const FamilyInviteState(
        fieldErrors: {'mobile': 'You cannot invite your own number.'},
      );
      return const InviteResult(InviteOutcome.invalid);
    }

    state = const FamilyInviteState(isSending: true);
    try {
      final sent = await ref
          .read(familyRepositoryProvider)
          .inviteMember(
            familyId: familyId,
            name: trimmedName,
            mobile: e164!,
            relationship: relationship!,
            permission: permission!,
          );
      if (ref.mounted) state = const FamilyInviteState();
      return InviteResult(InviteOutcome.sent, sent: sent, mobile: e164);
    } catch (e) {
      if (!ref.mounted) return const InviteResult(InviteOutcome.failed);
      if (await _expireIfUnauthenticated(ref, e)) {
        return const InviteResult(InviteOutcome.sessionExpired);
      }
      if (!ref.mounted) return const InviteResult(InviteOutcome.failed);
      final serverFieldErrors = _fieldErrors(e);
      state = FamilyInviteState(
        fieldErrors: serverFieldErrors,
        error: serverFieldErrors.isEmpty ? _describeSendError(e) : null,
      );
      return const InviteResult(InviteOutcome.failed);
    }
  }

  Map<String, String> _fieldErrors(Object error) {
    if (error is! ValidationException) return const {};
    return {
      for (final field in const [
        'name',
        'mobile',
        'relationship',
        'permission',
      ])
        if (error.fieldErrors[field] case [final first, ...]) field: first,
    };
  }

  String _describeSendError(Object error) {
    // The send-specific meaning of the documented codes, used only when the
    // backend gave no message of its own.
    final generic = _hasNoBackendMessage(error);
    final message = switch (_statusOf(error)) {
      403 when generic =>
        'Only the owner or an admin of this Safe Circle can invite members.',
      409 when generic =>
        'This number is already a member or already has a pending '
            'invitation.',
      _ => describeInvitationError(
        error,
        fallback: 'Could not send the invitation. Please try again.',
      ),
    };
    return _outcomeUnknown(error)
        ? '$message The invitation may still have been created — check '
              'before sending it again.'
        : message;
  }
}

final familyInviteProvider =
    NotifierProvider.autoDispose<FamilyInviteController, FamilyInviteState>(
      FamilyInviteController.new,
    );

// ---------------------------------------------------------------------------
// Receiving invitations
// ---------------------------------------------------------------------------

/// The signed-in user's invitations from `GET /family-invitations`.
///
/// Auto-disposed, so every visit to Pending Invitations fetches fresh data,
/// and it re-fetches when the signed-in user changes. A failure stays an
/// error until the screen retries; a 401 clears the session.
final pendingInvitationsProvider =
    FutureProvider.autoDispose<List<FamilyInvitation>>((ref) async {
      ref.watch(authSessionProvider.select((s) => s.user?.id));
      try {
        return await ref.watch(familyRepositoryProvider).fetchMyInvitations();
      } catch (e) {
        await _expireIfUnauthenticated(ref, e);
        rethrow;
      }
    }, retry: (_, _) => null);

enum InvitationAction { accept, reject }

enum InvitationResponseOutcome {
  /// The backend accepted/rejected it (2xx).
  done,

  /// `410`: the invitation expired.
  expired,

  /// `409` / `404`: already handled, cancelled or gone.
  unavailable,

  /// Any other failure; [InvitationResponseState.errors] explains.
  failed,

  /// `401`: the session has been cleared.
  sessionExpired,

  /// This invitation already has a request in flight.
  busy,
}

class InvitationResponseResult {
  const InvitationResponseResult(this.outcome, {this.message});

  final InvitationResponseOutcome outcome;

  /// The backend's own message on success, or the error text otherwise.
  final String? message;
}

class InvitationResponseState {
  const InvitationResponseState({
    this.inFlight = const {},
    this.errors = const {},
  });

  /// Invitation id → the action being sent for it.
  final Map<String, InvitationAction> inFlight;

  /// Invitation id → why the last action on it failed.
  final Map<String, String> errors;
}

/// Accepts or rejects one of the signed-in user's invitations. Never
/// retried automatically. After any answer from the backend the pending
/// list is re-fetched so the screen shows the server's current state; after
/// an accept the family list is refreshed too, because only then is the
/// user an active member.
class InvitationResponseController extends Notifier<InvitationResponseState> {
  @override
  InvitationResponseState build() {
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    return const InvitationResponseState();
  }

  Future<InvitationResponseResult> respond(
    String invitationId,
    InvitationAction action,
  ) async {
    if (state.inFlight.containsKey(invitationId)) {
      return const InvitationResponseResult(InvitationResponseOutcome.busy);
    }
    state = InvitationResponseState(
      inFlight: {...state.inFlight, invitationId: action},
      errors: {...state.errors}..remove(invitationId),
    );

    final repository = ref.read(familyRepositoryProvider);
    try {
      final message = switch (action) {
        InvitationAction.accept => await repository.acceptInvitation(
          invitationId,
        ),
        InvitationAction.reject => await repository.rejectInvitation(
          invitationId,
        ),
      };
      if (!ref.mounted) {
        return InvitationResponseResult(
          InvitationResponseOutcome.done,
          message: message,
        );
      }
      _finish(invitationId);
      ref.invalidate(pendingInvitationsProvider);
      if (action == InvitationAction.accept) {
        // Not awaited: the accept is confirmed whatever the refresh does,
        // and the Safe Circle list shows its own refresh errors.
        ref.read(familyProvider.notifier).loadFamilies();
      }
      return InvitationResponseResult(
        InvitationResponseOutcome.done,
        message: message,
      );
    } catch (e) {
      if (!ref.mounted) {
        return const InvitationResponseResult(InvitationResponseOutcome.failed);
      }
      if (await _expireIfUnauthenticated(ref, e)) {
        return const InvitationResponseResult(
          InvitationResponseOutcome.sessionExpired,
        );
      }
      if (!ref.mounted) {
        return const InvitationResponseResult(InvitationResponseOutcome.failed);
      }
      final status = e is ServerException ? e.statusCode : null;
      final outcome = switch (status) {
        410 => InvitationResponseOutcome.expired,
        404 || 409 => InvitationResponseOutcome.unavailable,
        _ => InvitationResponseOutcome.failed,
      };
      final verb = action == InvitationAction.accept ? 'accept' : 'reject';
      var message = describeInvitationError(
        e,
        fallback: 'Could not $verb the invitation. Please try again.',
      );
      if (_outcomeUnknown(e)) {
        message =
            '$message It may still have been ${verb}ed — refresh to check.';
      }
      _finish(invitationId, error: message);
      // The backend answered about this invitation: show its current state.
      if (outcome != InvitationResponseOutcome.failed) {
        ref.invalidate(pendingInvitationsProvider);
      }
      return InvitationResponseResult(outcome, message: message);
    }
  }

  void _finish(String invitationId, {String? error}) {
    state = InvitationResponseState(
      inFlight: {...state.inFlight}..remove(invitationId),
      errors: error == null
          ? ({...state.errors}..remove(invitationId))
          : {...state.errors, invitationId: error},
    );
  }
}

final invitationResponseProvider =
    NotifierProvider<InvitationResponseController, InvitationResponseState>(
      InvitationResponseController.new,
    );
