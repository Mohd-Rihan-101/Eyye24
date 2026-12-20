import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../auth/presentation/providers/auth_error_mapper.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../domain/family_group.dart';
import 'family_providers.dart';
import 'family_state.dart';
import '../utils/family_errors.dart';

/// What happened when Create was tapped — the screen navigates on it.
enum CreateFamilyOutcome {
  /// The backend created the family and the list was refreshed.
  created,

  /// The backend created the family, but the follow-up `GET /families`
  /// failed; [FamilyState.refreshWarning] explains and the list can be
  /// refreshed again.
  createdRefreshFailed,

  /// Local validation failed; no request was sent.
  invalid,

  /// The request failed; [FamilyState.createGroupError] /
  /// [FamilyState.createFieldErrors] explain why.
  failed,

  /// The server rejected the token (401); the session has been cleared.
  sessionExpired,

  /// A creation is already in flight; this tap was ignored.
  busy,
}

class CreateFamilyResult {
  const CreateFamilyResult(this.outcome, {this.family});

  final CreateFamilyOutcome outcome;

  /// The family as the backend returned it — only set once creation is
  /// confirmed.
  final FamilyGroup? family;

  bool get isCreated =>
      outcome == CreateFamilyOutcome.created ||
      outcome == CreateFamilyOutcome.createdRefreshFailed;
}

/// Drives Family/Safe Circle screens against the real Family API:
/// `GET /families` for the list and `POST /families` to create.
///
/// The list belongs to the signed-in user: it loads as soon as there is
/// one, and is dropped and reloaded whenever the user changes (logout,
/// another account).
///
/// There are deliberately no methods for inviting, removing, or changing a
/// member's permission — those APIs aren't integrated, so those actions stay
/// an honest "not connected yet" notice in the presentation layer.
class FamilyController extends Notifier<FamilyState> {
  /// Identifies the current [build]; async work started under an older one
  /// must not touch state.
  Object _session = Object();
  Future<bool>? _loadInFlight;

  @override
  FamilyState build() {
    final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
    final session = _session = Object();
    _loadInFlight = null;
    if (userId == null) return const FamilyState();

    Future.microtask(() {
      if (!_isStale(session)) loadFamilies();
    });
    return const FamilyState(listStatus: FamilyListStatus.loading);
  }

  bool _isStale(Object session) =>
      !ref.mounted || !identical(session, _session);

  /// Fetches the user's families. Also the Retry / pull-to-refresh action.
  /// Calls made while a fetch is already running share that one request.
  Future<void> loadFamilies() => _loadDeduped();

  Future<bool> _loadDeduped() {
    final inFlight = _loadInFlight;
    if (inFlight != null) return inFlight;
    late final Future<bool> future;
    future = _load().whenComplete(() {
      if (identical(_loadInFlight, future)) _loadInFlight = null;
    });
    return _loadInFlight = future;
  }

  /// Returns whether the list now reflects a fresh backend response.
  Future<bool> _load() async {
    final session = _session;
    final hasList = state.listStatus == FamilyListStatus.loaded;
    state = hasList
        ? state.copyWith(isRefreshing: true)
        : state.copyWith(
            listStatus: FamilyListStatus.loading,
            clearListError: true,
          );
    try {
      final groups = await ref.read(familyRepositoryProvider).fetchFamilies();
      if (_isStale(session)) return false;
      _reportOwnershipContradictions(groups);
      state = state.copyWith(
        groups: groups,
        listStatus: FamilyListStatus.loaded,
        isRefreshing: false,
        clearListError: true,
        clearRefreshWarning: true,
      );
      return true;
    } catch (e) {
      if (_isStale(session)) return false;
      if (await _expireIfUnauthenticated(e) || _isStale(session)) return false;
      final message = describeAuthError(
        e,
        fallback: 'Could not load your families. Please try again.',
      );
      // A failed refresh keeps the list already on screen; a failed first
      // load is an error state — never an empty list.
      state = hasList
          ? state.copyWith(isRefreshing: false, refreshWarning: message)
          : state.copyWith(
              listStatus: FamilyListStatus.error,
              listError: message,
              isRefreshing: false,
            );
      return false;
    }
  }

  /// Clears create-form errors (the form was reopened or edited).
  void clearCreateErrors() {
    if (state.createGroupError == null && state.createFieldErrors.isEmpty) {
      return;
    }
    state = state.copyWith(clearCreateError: true, createFieldErrors: const {});
  }

  /// Validates, then `POST /families` exactly once, then refreshes the list
  /// with `GET /families`. The POST is never retried automatically: after a
  /// failure the backend may still have created the family.
  Future<CreateFamilyResult> createGroup({
    required String name,
    required GroupType? type,
  }) async {
    if (state.isCreatingGroup) {
      return const CreateFamilyResult(CreateFamilyOutcome.busy);
    }
    final trimmedName = name.trim();
    if (trimmedName.isEmpty || type == null) {
      state = state.copyWith(
        clearCreateError: true,
        createFieldErrors: {
          if (trimmedName.isEmpty) 'name': 'Enter a family/group name',
          if (type == null) 'type': 'Select a group type',
        },
      );
      return const CreateFamilyResult(CreateFamilyOutcome.invalid);
    }
    // One Safe Circle per user: never ask the server for a second one.
    // (Unknown is not refused here: the create screens do not offer the
    // form until it is known, and the server has the final word.)
    if (state.ownsCircle == true) {
      state = state.copyWith(
        createGroupError: oneCircleLimitMessage,
        createFieldErrors: const {},
      );
      return const CreateFamilyResult(CreateFamilyOutcome.failed);
    }

    final session = _session;
    state = state.copyWith(
      isCreatingGroup: true,
      clearCreateError: true,
      createFieldErrors: const {},
    );

    final FamilyGroup created;
    try {
      created = await ref
          .read(familyRepositoryProvider)
          .createFamily(name: trimmedName, type: type);
    } catch (e) {
      if (_isStale(session)) {
        return const CreateFamilyResult(CreateFamilyOutcome.failed);
      }
      if (await _expireIfUnauthenticated(e)) {
        return const CreateFamilyResult(CreateFamilyOutcome.sessionExpired);
      }
      if (_isStale(session)) {
        return const CreateFamilyResult(CreateFamilyOutcome.failed);
      }
      final fieldErrors = _createFieldErrors(e);
      state = state.copyWith(
        isCreatingGroup: false,
        createGroupError: fieldErrors.isEmpty ? _describeCreateError(e) : null,
        clearCreateError: fieldErrors.isNotEmpty,
        createFieldErrors: fieldErrors,
      );
      // A refusal may mean the user already owns a circle (the one-circle
      // rule, enforced by the server): re-read the list so every create
      // entry point sees it.
      final status = familyErrorStatus(e);
      if (status == 403 || status == 409) unawaited(loadFamilies());
      return const CreateFamilyResult(CreateFamilyOutcome.failed);
    }
    if (_isStale(session)) {
      return CreateFamilyResult(CreateFamilyOutcome.created, family: created);
    }

    // A GET that started before the POST can't contain the new family — let
    // it settle, then fetch again.
    await _loadInFlight;
    final refreshed = !_isStale(session) && await _loadDeduped();
    if (_isStale(session)) {
      return CreateFamilyResult(CreateFamilyOutcome.created, family: created);
    }

    if (refreshed && state.groupById(created.id) != null) {
      state = state.copyWith(isCreatingGroup: false);
      return CreateFamilyResult(CreateFamilyOutcome.created, family: created);
    }

    // Creation is confirmed, but the list couldn't confirm it. Keep the
    // backend-returned family visible (never duplicated: the next successful
    // refresh replaces the whole list) and say the list may be out of date.
    state = state.copyWith(
      groups: refreshed
          ? state.groups
          : [
              for (final group in state.groups)
                if (group.id != created.id) group,
              created,
            ],
      listStatus: FamilyListStatus.loaded,
      clearListError: true,
      isRefreshing: false,
      isCreatingGroup: false,
      refreshWarning: refreshed
          ? '"${created.name}" was created, but it is not in your family '
                'list yet. Refresh to check again.'
          : '"${created.name}" was created, but your family list could not '
                'be refreshed. It may be out of date.',
    );
    return CreateFamilyResult(
      CreateFamilyOutcome.createdRefreshFailed,
      family: created,
    );
  }

  /// A 401 means the stored token is no longer valid: clear the session
  /// (the router then returns to Login), exactly as profile saving does.
  Future<bool> _expireIfUnauthenticated(Object error) async {
    if (error is! UnauthorizedException || error.statusCode != 401) {
      return false;
    }
    try {
      await ref.read(authSessionProvider.notifier).expireSession();
      return true;
    } catch (_) {
      return false; // Couldn't clear it — fall back to showing the error.
    }
  }

  Map<String, String> _createFieldErrors(Object error) {
    if (error is! ValidationException) return const {};
    return {
      for (final field in const ['name', 'type'])
        if (error.fieldErrors[field] case [final first, ...]) field: first,
    };
  }

  /// Like [describeAuthError], plus a caution whenever the client can't
  /// tell whether the backend created the family (no response, an
  /// unreadable one, or a server error).
  String _describeCreateError(Object error) {
    // The server's own reason when it sent one (e.g. "You already have a
    // Safe Circle"); otherwise a fixed text for a refusal.
    final message = describeFamilyError(
      error,
      fallback: 'Could not create your family. Please try again.',
      statusDefaults: const {
        403: createRefusedMessage,
        409: oneCircleLimitMessage,
      },
    );
    final outcomeUnknown =
        error is RequestTimeoutException ||
        error is NetworkException ||
        error is UnknownException ||
        (error is ServerException &&
            (error.statusCode == null || error.statusCode! >= 500));
    return outcomeUnknown
        ? '$message Your family may still have been created — check your '
              'family list before trying again.'
        : message;
  }

  /// The backend's `is_owner` and `owner_id` have been seen to disagree.
  /// The UI uses the backend's fields as given; a mismatch is only logged
  /// (debug builds, IDs only) so it can be reported to the backend team.
  void _reportOwnershipContradictions(List<FamilyGroup> groups) {
    final userId = ref.read(authSessionProvider).user?.id.toString();
    if (userId == null) return;
    for (final group in groups) {
      final isOwner = group.isOwner;
      final ownerId = group.ownerId;
      if (isOwner != null &&
          ownerId != null &&
          isOwner != (ownerId == userId)) {
        AppLogger.warning(
          'Family ${group.id}: is_owner=$isOwner contradicts '
          'owner_id=$ownerId for user $userId.',
        );
      }
    }
  }
}

final familyProvider = NotifierProvider<FamilyController, FamilyState>(
  FamilyController.new,
);
