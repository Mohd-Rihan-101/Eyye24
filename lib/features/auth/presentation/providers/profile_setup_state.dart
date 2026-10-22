import '../../../profile/domain/profile_update.dart';

/// In-memory form + submission state for the Create Your Profile step.
///
/// Fields follow the Profile API: `name` (required), `age_group`
/// (required), `gender` (optional), `relationship` (required),
/// `profile_photo` (optional).
class ProfileSetupState {
  const ProfileSetupState({
    this.name = '',
    this.photo,
    this.ageGroup,
    this.gender,
    this.relationship,
    this.submitAttempted = false,
    this.isSubmitting = false,
    this.submitError,
    this.photoError,
    this.serverFieldErrors = const {},
  });

  final String name;

  /// Locally picked photo that already passed [validateProfilePhoto].
  final ProfilePhotoFile? photo;

  final ProfileAgeGroup? ageGroup;
  final ProfileGender? gender;
  final ProfileRelationship? relationship;

  /// Continue was tapped at least once — from then on missing required
  /// fields show their errors, not only fields the user has touched.
  final bool submitAttempted;

  /// `POST /profile` (then `GET /me`) is in flight.
  final bool isSubmitting;

  /// Request-level error (network, timeout, 403, 429, 5xx, 422 message).
  final String? submitError;

  /// Photo rejected locally (type/size) or by the picker.
  final String? photoError;

  /// First 422 message per backend field (`name`, `age_group`, ...).
  final Map<String, String> serverFieldErrors;

  String get trimmedName => name.trim();
  String? get photoPath => photo?.path;

  String? get nameError =>
      serverFieldErrors['name'] ??
      (submitAttempted ? validateProfileName(trimmedName) : null);

  String? get ageGroupError =>
      serverFieldErrors['age_group'] ??
      (submitAttempted && ageGroup == null ? 'Select your age group' : null);

  String? get genderError => serverFieldErrors['gender'];

  String? get relationshipError =>
      serverFieldErrors['relationship'] ??
      (submitAttempted && relationship == null
          ? 'Select a relationship'
          : null);

  String? get displayedPhotoError =>
      photoError ?? serverFieldErrors['profile_photo'];

  /// Required: name (2–100), age group, relationship. Photo/gender optional.
  bool get isValid =>
      validateProfileName(trimmedName) == null &&
      ageGroup != null &&
      relationship != null;

  ProfileSetupState copyWith({
    String? name,
    ProfilePhotoFile? photo,
    bool clearPhoto = false,
    ProfileAgeGroup? ageGroup,
    ProfileGender? gender,
    bool clearGender = false,
    ProfileRelationship? relationship,
    bool? submitAttempted,
    bool? isSubmitting,
    String? submitError,
    bool clearSubmitError = false,
    String? photoError,
    bool clearPhotoError = false,
    Map<String, String>? serverFieldErrors,
  }) {
    return ProfileSetupState(
      name: name ?? this.name,
      photo: clearPhoto ? null : (photo ?? this.photo),
      ageGroup: ageGroup ?? this.ageGroup,
      gender: clearGender ? null : (gender ?? this.gender),
      relationship: relationship ?? this.relationship,
      submitAttempted: submitAttempted ?? this.submitAttempted,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      submitError: clearSubmitError ? null : (submitError ?? this.submitError),
      photoError: clearPhotoError ? null : (photoError ?? this.photoError),
      serverFieldErrors: serverFieldErrors ?? this.serverFieldErrors,
    );
  }
}
