import 'family_member.dart';

/// Group type selector shown when creating a Safe Circle.
///
/// These are the only values `POST /families` accepts for `type`.
enum GroupType {
  home,
  villa,
  mansion;

  /// The value sent to / received from the backend (`home`, `villa`,
  /// `mansion`).
  String get apiValue => name;

  /// Null for a missing or unrecognised backend value — never a guess.
  static GroupType? fromApiValue(String? value) {
    final normalized = value?.trim().toLowerCase();
    for (final type in values) {
      if (type.apiValue == normalized) return type;
    }
    return null;
  }
}

extension GroupTypeLabel on GroupType {
  String get label => switch (this) {
    GroupType.home => 'Home',
    GroupType.villa => 'Villa',
    GroupType.mansion => 'Mansion',
  };
}

/// A Safe Circle (family group), as returned by `POST /families` and
/// `GET /families`.
///
/// Only [id] and [name] are required; every other field is null when the
/// backend omits it or sends something unusable — nothing is invented.
/// [isOwner], [ownerId] and [myPermission] are kept exactly as the backend
/// reported them (they have been observed to disagree); no ownership rule is
/// derived from them here.
class FamilyGroup {
  const FamilyGroup({
    required this.id,
    required this.name,
    this.typeValue,
    this.ownerId,
    this.isOwner,
    this.myPermission,
    this.membersCount,
    this.joinCode,
    this.joinCodeEnabled,
    this.createdAt,
    this.members = const [],
  });

  /// Backend family ID. Kept as a string because the API may send it as a
  /// number or a numeric string.
  final String id;
  final String name;

  /// The backend's raw `type` value, preserved even when it isn't one of the
  /// known [GroupType]s.
  final String? typeValue;
  final String? ownerId;
  final bool? isOwner;

  /// The backend's raw `my_permission` value.
  final String? myPermission;
  final int? membersCount;
  final String? joinCode;
  final bool? joinCodeEnabled;
  final DateTime? createdAt;

  /// Not provided by the families endpoints — stays empty until a members
  /// API is integrated. Use [membersCount] for the count.
  final List<FamilyMember> members;

  GroupType? get type => GroupType.fromApiValue(typeValue);

  /// Display label for the type: the known label, else the backend's own
  /// value, else null.
  String? get typeLabel => type?.label ?? typeValue;

  /// Parses one family object. Throws a [FormatException] when a required
  /// field (`id`, `name`) is missing or malformed.
  factory FamilyGroup.fromJson(Map<String, dynamic> json) {
    final id = _asId(json['id']);
    if (id == null) {
      throw const FormatException('Family is missing a valid id.');
    }
    final name = json['name'];
    if (name is! String || name.trim().isEmpty) {
      throw const FormatException('Family is missing a valid name.');
    }
    final type = json['type'];
    final permission = json['my_permission'];
    final joinCode = json['join_code'];
    final createdAt = json['created_at'];
    return FamilyGroup(
      id: id,
      name: name.trim(),
      typeValue: type is String && type.trim().isNotEmpty ? type.trim() : null,
      ownerId: _asId(json['owner_id']),
      isOwner: _asBool(json['is_owner']),
      myPermission: permission is String && permission.trim().isNotEmpty
          ? permission.trim()
          : null,
      membersCount: _asInt(json['members_count']),
      joinCode: joinCode is String && joinCode.isNotEmpty ? joinCode : null,
      joinCodeEnabled: _asBool(json['join_code_enabled']),
      createdAt: createdAt is String ? DateTime.tryParse(createdAt) : null,
    );
  }
}

/// Accepts a whole number or a non-empty string (IDs arrive as either).
String? _asId(Object? value) {
  if (value is int) return value.toString();
  if (value is double && value == value.truncateToDouble()) {
    return value.toInt().toString();
  }
  if (value is String && value.trim().isNotEmpty) return value.trim();
  return null;
}

/// Accepts a whole number or a numeric string ("3").
int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is double && value == value.truncateToDouble()) {
    return value.toInt();
  }
  if (value is String) return int.tryParse(value.trim());
  return null;
}

/// Accepts a bool, 0/1, or their string forms.
bool? _asBool(Object? value) {
  if (value is bool) return value;
  return switch (value is String ? value.trim().toLowerCase() : value) {
    1 || '1' || 'true' => true,
    0 || '0' || 'false' => false,
    _ => null,
  };
}
