/// Permission level for a Safe Circle member.
///
/// Exactly the documented `permission` values (FAMILY-SAFE-CIRCLE-API-
/// ENDPOINTS.txt: `view`, `admin`, `emergency_only`).
enum PermissionLevel {
  view,
  admin,
  emergencyOnly;

  /// The value sent to the backend.
  String get apiValue => switch (this) {
    PermissionLevel.view => 'view',
    PermissionLevel.admin => 'admin',
    PermissionLevel.emergencyOnly => 'emergency_only',
  };

  /// Null for a missing or unrecognised backend `permission` — never a
  /// guess. `view` and `admin` are the values seen from the API.
  static PermissionLevel? fromApiValue(String? value) =>
      switch (value?.trim().toLowerCase()) {
        'view' => PermissionLevel.view,
        'admin' => PermissionLevel.admin,
        'emergency_only' || 'emergency-only' => PermissionLevel.emergencyOnly,
        _ => null,
      };
}

extension PermissionLevelLabel on PermissionLevel {
  String get label => switch (this) {
    PermissionLevel.view => 'View',
    PermissionLevel.admin => 'Admin',
    PermissionLevel.emergencyOnly => 'Emergency Only',
  };
}

/// A member of a family, as returned by `GET /families/{id}/members`.
///
/// Only [id] is required; everything else is null (or a neutral fallback
/// for [displayName]) when the backend omits it — nothing is invented.
/// Backend enum-like values ([relationship], [permissionValue], [status])
/// are kept raw and only prettified for display.
class FamilyMember {
  const FamilyMember({
    required this.id,
    required this.displayName,
    this.userId,
    this.permissionValue,
    this.relationship,
    this.status,
    this.isOwner = false,
    this.joinedAt,
    this.mobileNumber,
    this.profilePhoto,
    this.isCurrentUser = false,
  });

  /// Shown when the backend sends no usable name.
  static const String unnamed = 'Unnamed member';

  /// The family *membership* ID (`member_id`) — not the account ID.
  final String id;

  /// The member's account ID (`user.id`).
  final String? userId;

  final String displayName;

  /// The backend's raw `permission` value (e.g. `admin`, `view`).
  final String? permissionValue;

  /// The backend's raw `relationship` value (e.g. `brother`).
  final String? relationship;

  /// The backend's raw `status` value (e.g. `active`).
  final String? status;

  /// True only when the backend says `is_owner: true`.
  final bool isOwner;
  final DateTime? joinedAt;
  final String? mobileNumber;

  /// `user.profile_photo` exactly as sent; see [profilePhotoUrl].
  final String? profilePhoto;

  /// Whether this member is the signed-in account ([userId] matches). Set
  /// by the presentation layer, never by the backend.
  final bool isCurrentUser;

  PermissionLevel? get permissionLevel =>
      PermissionLevel.fromApiValue(permissionValue);

  /// `Admin` / `View`, or the backend's own value prettified when it isn't
  /// a known level.
  String? get permissionLabel =>
      permissionLevel?.label ?? _humanize(permissionValue);

  /// `brother` → `Brother`, `step_father` → `Step Father`.
  String? get relationshipLabel => _humanize(relationship);

  String? get statusLabel => _humanize(status);

  bool get isActive => status?.trim().toLowerCase() == 'active';

  /// [profilePhoto] when it is an absolute http(s) URL, else null — a
  /// relative path is never joined onto a guessed host.
  String? get profilePhotoUrl {
    final uri = Uri.tryParse(profilePhoto?.trim() ?? '');
    if (uri == null || uri.host.isEmpty) return null;
    return uri.isScheme('https') || uri.isScheme('http')
        ? uri.toString()
        : null;
  }

  /// Parses one member object. Throws a [FormatException] when `member_id`
  /// is missing or malformed.
  factory FamilyMember.fromJson(Map<String, dynamic> json) {
    final id = _asId(json['member_id']);
    if (id == null) {
      throw const FormatException('Member is missing a valid member_id.');
    }
    final rawUser = json['user'];
    final user = rawUser is Map ? rawUser : const <String, dynamic>{};
    final joinedAt = json['joined_at'];
    return FamilyMember(
      id: id,
      userId: _asId(user['id']),
      displayName: _asText(user['name']) ?? unnamed,
      mobileNumber: _asText(user['mobile']),
      profilePhoto: _asText(user['profile_photo']),
      relationship: _asText(json['relationship']),
      permissionValue: _asText(json['permission']),
      status: _asText(json['status']),
      isOwner: json['is_owner'] == true,
      joinedAt: joinedAt is String ? DateTime.tryParse(joinedAt) : null,
    );
  }

  FamilyMember copyWith({bool? isCurrentUser}) {
    return FamilyMember(
      id: id,
      displayName: displayName,
      userId: userId,
      permissionValue: permissionValue,
      relationship: relationship,
      status: status,
      isOwner: isOwner,
      joinedAt: joinedAt,
      mobileNumber: mobileNumber,
      profilePhoto: profilePhoto,
      isCurrentUser: isCurrentUser ?? this.isCurrentUser,
    );
  }
}

/// Accepts a whole number or a non-empty string (IDs arrive as either).
String? _asId(Object? value) {
  if (value is int) return value.toString();
  if (value is double && value == value.truncateToDouble()) {
    return value.toInt().toString();
  }
  return _asText(value);
}

String? _asText(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

/// `emergency_only` → `Emergency Only`. Null for null/blank input.
String? _humanize(String? value) {
  final words = (value ?? '')
      .split(RegExp(r'[_\-\s]+'))
      .where((word) => word.isNotEmpty);
  if (words.isEmpty) return null;
  return words
      .map((word) => word[0].toUpperCase() + word.substring(1))
      .join(' ');
}
