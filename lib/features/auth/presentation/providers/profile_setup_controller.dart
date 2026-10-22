import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../profile/domain/profile_update.dart';
import '../../../profile/presentation/providers/profile_providers.dart';
import 'auth_error_mapper.dart';
import 'auth_session_controller.dart';
import 'profile_setup_state.dart';

/// What happened when Continue was tapped — the screen navigates on it.
enum ProfileSubmitOutcome {
  /// Saved, `/me` refreshed, and the backend reports the profile complete.
  success,

  /// Local validation failed; no request was sent.
  invalid,

  /// The request failed; [ProfileSetupState.submitError] explains why.
  failed,

  /// The server rejected the token (401); the session has been cleared.
  sessionExpired,

  /// A submission is already in flight; this tap was ignored.
  busy,
}

/// Drives Create Your Profile against the real Profile API:
/// validate -> `POST /profile` (multipart) -> `GET /me` -> done.
///
/// Profile completion is never decided here — only the backend's
/// `is_profile_complete` from `/me` counts.
class ProfileSetupController extends Notifier<ProfileSetupState> {
  @override
  ProfileSetupState build() {
    // Prefill from the signed-in user so reopening this screen (e.g. an
    // already-complete user) never starts from an empty form that could
    // overwrite their saved profile.
    final user = ref.read(authSessionProvider).user;
    return ProfileSetupState(
      name: user?.name ?? '',
      ageGroup: ProfileAgeGroup.fromApiValue(user?.ageGroup),
      gender: ProfileGender.fromApiValue(user?.gender),
      relationship: ProfileRelationship.fromApiValue(user?.relationship),
    );
  }

  void updateName(String value) => state = state.copyWith(
    name: value,
    serverFieldErrors: _without('name'),
  );

  void selectAgeGroup(ProfileAgeGroup? value) => state = state.copyWith(
    ageGroup: value,
    serverFieldErrors: _without('age_group'),
  );

  void selectGender(ProfileGender? value) => state = state.copyWith(
    gender: value,
    clearGender: value == null,
    serverFieldErrors: _without('gender'),
  );

  void selectRelationship(ProfileRelationship? value) => state = state.copyWith(
    relationship: value,
    serverFieldErrors: _without('relationship'),
  );

  /// Opens the gallery and accepts the photo only if it meets the API's
  /// type/size rules; an invalid pick is rejected with a message and never
  /// uploaded.
  Future<void> pickPhoto() async {
    if (state.isSubmitting) return;
    final ProfilePhotoFile? picked;
    try {
      picked = await ref.read(profilePhotoPickerProvider).pickFromGallery();
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(
        photoError: 'Could not open your photos. Please try again.',
      );
      return;
    }
    if (!ref.mounted || picked == null) return;
    final error = validateProfilePhoto(picked);
    state = error == null
        ? state.copyWith(
            photo: picked,
            clearPhotoError: true,
            serverFieldErrors: _without('profile_photo'),
          )
        : state.copyWith(clearPhoto: true, photoError: error);
  }

  /// The validated request, or null if any required field is missing or
  /// invalid.
  ProfileUpdateRequest? buildRequest() {
    if (!state.isValid) return null;
    final photo = state.photo;
    if (photo != null && validateProfilePhoto(photo) != null) return null;
    return ProfileUpdateRequest(
      name: state.trimmedName,
      ageGroup: state.ageGroup!,
      relationship: state.relationship!,
      gender: state.gender,
      photo: photo,
    );
  }

  Future<ProfileSubmitOutcome> submit() async {
    if (state.isSubmitting) return ProfileSubmitOutcome.busy;
    final request = buildRequest();
    if (request == null) {
      state = state.copyWith(submitAttempted: true, clearSubmitError: true);
      return ProfileSubmitOutcome.invalid;
    }

    state = state.copyWith(
      submitAttempted: true,
      isSubmitting: true,
      clearSubmitError: true,
      serverFieldErrors: const {},
    );

    try {
      await ref.read(profileRepositoryProvider).updateProfile(request);
    } catch (e) {
      return _fail(e, fallback: 'Could not save your profile. Please try again.');
    }

    try {
      final me = await ref
          .read(authSessionProvider.notifier)
          .refreshCurrentUser();
      if (!me.isProfileComplete) {
        return _fail(
          null,
          fallback:
              'Your profile was saved but is not marked complete yet. '
              'Please try again.',
        );
      }
    } catch (e) {
      return _fail(
        e,
        fallback: 'Your profile was saved, but we could not confirm it. '
            'Please try again.',
      );
    }
    // Stays "submitting" on success so the button can't fire again while
    // the screen navigates away.
    return ProfileSubmitOutcome.success;
  }

  Future<ProfileSubmitOutcome> _fail(Object? error, {required String fallback}) async {
    if (error is UnauthorizedException && error.statusCode == 401) {
      await ref.read(authSessionProvider.notifier).expireSession();
      if (ref.mounted) state = state.copyWith(isSubmitting: false);
      return ProfileSubmitOutcome.sessionExpired;
    }
    if (!ref.mounted) return ProfileSubmitOutcome.failed;
    state = state.copyWith(
      isSubmitting: false,
      submitError: error == null
          ? fallback
          : describeAuthError(error, fallback: fallback),
      serverFieldErrors: error is ValidationException
          ? {
              for (final entry in error.fieldErrors.entries)
                entry.key: entry.value.first,
            }
          : const {},
    );
    return ProfileSubmitOutcome.failed;
  }

  Map<String, String> _without(String field) =>
      Map.of(state.serverFieldErrors)..remove(field);
}

/// Auto-disposed so each visit starts from the current user's saved
/// profile rather than a stale draft from a previous session.
final profileSetupProvider =
    NotifierProvider.autoDispose<ProfileSetupController, ProfileSetupState>(
      ProfileSetupController.new,
    );
