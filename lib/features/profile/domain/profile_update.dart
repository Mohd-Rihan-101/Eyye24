/// Profile API contract (`POST /profile`, multipart/form-data): field enums,
/// client-side validation mirroring the backend rules, and the request model.
///
/// Every enum pairs the label shown in the UI with the exact lowercase value
/// the backend accepts — only [apiValue] is ever sent.
library;

/// `age_group` (required).
enum ProfileAgeGroup {
  child('Child', 'child'),
  teen('Teen', 'teen'),
  adult('Adult', 'adult'),
  senior('Senior', 'senior');

  const ProfileAgeGroup(this.label, this.apiValue);
  final String label;
  final String apiValue;

  static ProfileAgeGroup? fromLabel(String? label) =>
      _byLabel(values, label, (e) => e.label);
  static ProfileAgeGroup? fromApiValue(String? value) =>
      _byLabel(values, value, (e) => e.apiValue);
}

/// `gender` (optional).
enum ProfileGender {
  male('Male', 'male'),
  female('Female', 'female'),
  other('Other', 'other');

  const ProfileGender(this.label, this.apiValue);
  final String label;
  final String apiValue;

  static ProfileGender? fromLabel(String? label) =>
      _byLabel(values, label, (e) => e.label);
  static ProfileGender? fromApiValue(String? value) =>
      _byLabel(values, value, (e) => e.apiValue);
}

/// `relationship` (required).
enum ProfileRelationship {
  father('Father', 'father'),
  mother('Mother', 'mother'),
  son('Son', 'son'),
  daughter('Daughter', 'daughter'),
  husband('Husband', 'husband'),
  wife('Wife', 'wife'),
  brother('Brother', 'brother'),
  sister('Sister', 'sister'),
  grandfather('Grandfather', 'grandfather'),
  grandmother('Grandmother', 'grandmother'),
  guardian('Guardian', 'guardian'),
  other('Other', 'other');

  const ProfileRelationship(this.label, this.apiValue);
  final String label;
  final String apiValue;

  static ProfileRelationship? fromLabel(String? label) =>
      _byLabel(values, label, (e) => e.label);
  static ProfileRelationship? fromApiValue(String? value) =>
      _byLabel(values, value, (e) => e.apiValue);
}

T? _byLabel<T>(List<T> values, String? key, String Function(T) keyOf) {
  if (key == null) return null;
  for (final value in values) {
    if (keyOf(value) == key) return value;
  }
  return null;
}

/// Backend `name` rule: required, 2–100 characters.
const int profileNameMinLength = 2;
const int profileNameMaxLength = 100;

/// Validates an already-trimmed name. Length is counted in Unicode code
/// points (like the backend's string-length check), not UTF-16 units, so a
/// name with emoji or non-Latin characters isn't miscounted.
String? validateProfileName(String trimmedName) {
  final length = trimmedName.runes.length;
  if (length == 0) return 'Enter your full name';
  if (length < profileNameMinLength) {
    return 'Name must be at least $profileNameMinLength characters';
  }
  if (length > profileNameMaxLength) {
    return 'Name must be $profileNameMaxLength characters or fewer';
  }
  return null;
}

/// Backend `profile_photo` rule: jpg / jpeg / png / webp, at most 5 MB.
const Set<String> profilePhotoExtensions = {'jpg', 'jpeg', 'png', 'webp'};
const int profilePhotoMaxBytes = 5 * 1024 * 1024;

/// A photo the user picked, not yet uploaded.
class ProfilePhotoFile {
  const ProfilePhotoFile({
    required this.path,
    required this.fileName,
    required this.sizeBytes,
  });

  final String path;
  final String fileName;
  final int sizeBytes;

  /// Lowercase extension without the dot, or '' if there is none.
  String get extension {
    final dot = fileName.lastIndexOf('.');
    return dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
  }

  /// MIME type matching [extension] (only meaningful once validated).
  String get mimeType => switch (extension) {
    'png' => 'image/png',
    'webp' => 'image/webp',
    _ => 'image/jpeg',
  };
}

String? validateProfilePhoto(ProfilePhotoFile photo) {
  if (!profilePhotoExtensions.contains(photo.extension)) {
    return 'Choose a JPG, PNG or WEBP image';
  }
  if (photo.sizeBytes > profilePhotoMaxBytes) {
    return 'Photo must be 5 MB or smaller';
  }
  return null;
}

/// A validated `POST /profile` payload.
class ProfileUpdateRequest {
  const ProfileUpdateRequest({
    required this.name,
    required this.ageGroup,
    required this.relationship,
    this.gender,
    this.photo,
  });

  final String name;
  final ProfileAgeGroup ageGroup;
  final ProfileRelationship relationship;
  final ProfileGender? gender;
  final ProfilePhotoFile? photo;

  /// Text fields exactly as the API names them. Optional fields are omitted
  /// entirely when unset, never sent as empty strings.
  Map<String, String> toFields() => {
    'name': name,
    'age_group': ageGroup.apiValue,
    if (gender != null) 'gender': gender!.apiValue,
    'relationship': relationship.apiValue,
  };
}
