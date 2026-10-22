import 'family_member.dart';

/// The documented `relationship` values for `POST /families/{id}/invitations`
/// (FAMILY-SAFE-CIRCLE-API-ENDPOINTS.txt). Nothing else is ever sent.
enum FamilyRelationship {
  father,
  mother,
  son,
  daughter,
  husband,
  wife,
  brother,
  sister,
  grandfather,
  grandmother,
  guardian,
  other;

  /// The value sent to the backend — the enum name, which matches exactly.
  String get apiValue => name;

  /// `brother` → `Brother`.
  String get label => name[0].toUpperCase() + name.substring(1);

  /// Null for a missing or unrecognised value — never a guess.
  static FamilyRelationship? fromApiValue(String? value) {
    final normalized = value?.trim().toLowerCase();
    for (final relationship in values) {
      if (relationship.apiValue == normalized) return relationship;
    }
    return null;
  }
}

/// The documented invitation statuses.
enum InvitationStatus {
  pending,
  accepted,
  rejected,
  expired,
  cancelled;

  String get label => name[0].toUpperCase() + name.substring(1);

  /// Null for a missing or unrecognised value — never a guess.
  static InvitationStatus? fromApiValue(String? value) {
    final normalized = value?.trim().toLowerCase();
    for (final status in values) {
      if (status.name == normalized) return status;
    }
    return null;
  }
}

/// The app's only supported country code (the login screen offers just
/// +91 too).
const String defaultCountryCode = '+91';

/// [input] in the E.164 form the API requires (`+919876543210`), or null
/// when it can't be one.
///
/// Accepts an already international number (`+44 20 7946 0958`), or an
/// Indian number written as 10 digits, `0` + 10 digits or `91` + 10 digits.
/// Spaces, dashes, dots and brackets are ignored; anything else is invalid.
String? toE164Mobile(String input) {
  final compact = input.trim().replaceAll(RegExp(r'[\s\-().]'), '');
  if (compact.startsWith('+')) {
    final digits = compact.substring(1);
    return RegExp(r'^[1-9][0-9]{7,14}$').hasMatch(digits) ? compact : null;
  }
  if (!RegExp(r'^[0-9]+$').hasMatch(compact)) return null;
  final national = switch (compact.length) {
    10 => compact,
    11 when compact.startsWith('0') => compact.substring(1),
    12 when compact.startsWith('91') => compact.substring(2),
    _ => null,
  };
  if (national == null || national.startsWith('0')) return null;
  return '$defaultCountryCode$national';
}

/// A family invitation, as returned by `GET /family-invitations` (and, when
/// the backend includes it, by `POST /families/{id}/invitations`).
///
/// The response body of these endpoints is not documented, so only [id] is
/// required and every other field is null when the backend omits it —
/// nothing is invented. Enum-like values are kept raw and only parsed for
/// display/logic.
class FamilyInvitation {
  const FamilyInvitation({
    required this.id,
    this.familyId,
    this.familyName,
    this.inviterName,
    this.mobile,
    this.relationship,
    this.permissionValue,
    this.statusValue,
    this.expiresAt,
    this.createdAt,
  });

  final String id;
  final String? familyId;
  final String? familyName;
  final String? inviterName;
  final String? mobile;

  /// The backend's raw `relationship` value.
  final String? relationship;

  /// The backend's raw `permission` value.
  final String? permissionValue;

  /// The backend's raw `status` value.
  final String? statusValue;
  final DateTime? expiresAt;
  final DateTime? createdAt;

  InvitationStatus? get status => InvitationStatus.fromApiValue(statusValue);

  String? get relationshipLabel =>
      FamilyRelationship.fromApiValue(relationship)?.label ?? relationship;

  String? get permissionLabel =>
      PermissionLevel.fromApiValue(permissionValue)?.label ?? permissionValue;

  String? get statusLabel => status?.label ?? statusValue;

  /// The backend says it expired, or its expiry time has passed.
  bool isExpired(DateTime now) =>
      status == InvitationStatus.expired ||
      (expiresAt != null && !expiresAt!.isAfter(now));

  /// Whether Accept/Reject are offered. `GET /family-invitations` is
  /// documented to return pending invitations, so a missing status counts
  /// as pending; the backend still has the final say (`409`/`410`).
  bool canRespond(DateTime now) =>
      (status == null || status == InvitationStatus.pending) && !isExpired(now);

  /// Parses one invitation object. Throws a [FormatException] when it has no
  /// usable `id` (or `invitation_id`).
  factory FamilyInvitation.fromJson(Map<String, dynamic> json) {
    final id = _asId(json['id']) ?? _asId(json['invitation_id']);
    if (id == null) {
      throw const FormatException('Invitation is missing a valid id.');
    }
    final family = json['family'];
    final inviter = json['invited_by'] ?? json['inviter'];
    return FamilyInvitation(
      id: id,
      familyId: family is Map ? _asId(family['id']) : _asId(json['family_id']),
      familyName: family is Map
          ? _asText(family['name'])
          : _asText(json['family_name']),
      inviterName: inviter is Map
          ? _asText(inviter['name'])
          : _asText(json['inviter_name'] ?? json['invited_by_name']),
      mobile: _asText(json['mobile']),
      relationship: _asText(json['relationship']),
      permissionValue: _asText(json['permission']),
      statusValue: _asText(json['status']),
      expiresAt: _asDate(json['expires_at']),
      createdAt: _asDate(json['created_at']),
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

DateTime? _asDate(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;
