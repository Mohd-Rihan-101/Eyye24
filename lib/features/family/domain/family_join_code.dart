import 'family_group.dart';

/// A family's Join Code, as returned by `GET /families/{id}/join-code`,
/// `POST .../join-code/regenerate` and `PATCH .../join-code`.
///
/// The response bodies are not documented, so both fields are nullable and
/// the common key spellings are accepted (`join_code` / `code`,
/// `join_code_enabled` / `enabled` / `is_enabled`). Nothing is invented: a
/// missing code is shown as unavailable, never made up.
class JoinCodeInfo {
  const JoinCodeInfo({this.code, this.enabled});

  final String? code;
  final bool? enabled;

  /// Parses one Join Code object. Throws a [FormatException] when it has
  /// neither a code nor an enabled flag — there is nothing to show.
  factory JoinCodeInfo.fromJson(Map<String, dynamic> json) {
    final code = _asText(json['join_code'] ?? json['code']);
    final enabled = _asBool(
      json['join_code_enabled'] ?? json['enabled'] ?? json['is_enabled'],
    );
    if (code == null && enabled == null) {
      throw const FormatException('Join Code response has no code or flag.');
    }
    return JoinCodeInfo(code: code, enabled: enabled);
  }

  /// What `GET /families` already says about the code, when it says
  /// anything.
  static JoinCodeInfo? fromFamily(FamilyGroup family) =>
      family.joinCode == null && family.joinCodeEnabled == null
      ? null
      : JoinCodeInfo(code: family.joinCode, enabled: family.joinCodeEnabled);
}

/// The basic family information `POST /families/join-code/validate`
/// returns. Validating does NOT join the family.
///
/// The body is not documented: the family is read from `data`, or
/// `data.family`. Only [familyName] is required — without it the user
/// can't tell what they would be joining.
class JoinCodePreview {
  const JoinCodePreview({
    required this.familyName,
    this.familyId,
    this.typeValue,
    this.membersCount,
    this.ownerName,
  });

  final String familyName;
  final String? familyId;
  final String? typeValue;
  final int? membersCount;
  final String? ownerName;

  String? get typeLabel => GroupType.fromApiValue(typeValue)?.label ?? typeValue;

  factory JoinCodePreview.fromJson(Map<String, dynamic> json) {
    final family = json['family'] is Map
        ? (json['family'] as Map).cast<String, dynamic>()
        : json;
    final name = _asText(family['name'] ?? family['family_name']);
    if (name == null) {
      throw const FormatException('Join Code preview has no family name.');
    }
    final owner = family['owner'] ?? json['owner'];
    return JoinCodePreview(
      familyName: name,
      familyId: _asId(family['id'] ?? family['family_id']),
      typeValue: _asText(family['type']),
      membersCount: _asInt(family['members_count']),
      ownerName: owner is Map
          ? _asText(owner['name'])
          : _asText(family['owner_name'] ?? json['owner_name']),
    );
  }
}

/// Upper-cases and strips spaces/dashes from a typed Join Code
/// (`ey8k d72p` → `EY8KD72P`). The documented example is 8 letters/digits;
/// the length is not documented, so only emptiness is checked locally.
String normalizeJoinCode(String input) =>
    input.replaceAll(RegExp(r'[\s\-]'), '').toUpperCase();

String? _asId(Object? value) {
  if (value is int) return value.toString();
  if (value is double && value == value.truncateToDouble()) {
    return value.toInt().toString();
  }
  return _asText(value);
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is double && value == value.truncateToDouble()) {
    return value.toInt();
  }
  if (value is String) return int.tryParse(value.trim());
  return null;
}

String? _asText(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

bool? _asBool(Object? value) {
  if (value is bool) return value;
  return switch (value is String ? value.trim().toLowerCase() : value) {
    1 || '1' || 'true' => true,
    0 || '0' || 'false' => false,
    _ => null,
  };
}
