/// Tolerant readers for the Phase 1 location responses.
///
/// The Postman collection documents the request bodies and the response
/// FIELD NAMES (`tracking_enabled`, `sharing_enabled`, `history_enabled`,
/// `last_recorded_at`, `is_stale`, and the upload fields), but not the
/// response envelopes. So these readers only ever look up documented field
/// names; they accept a value at the top level of `data` or one level down
/// (e.g. `data.status.tracking_enabled`), and accept Laravel's usual
/// encodings (decimal columns as strings, booleans as 0/1). Nothing is
/// invented: a field that is not found is null.
library;

/// The `data` of a `{success, message, data}` envelope, or the body itself
/// when there is no envelope.
Object? unwrapData(Object? body) {
  if (body is Map && body.containsKey('data')) return body['data'];
  return body;
}

/// [key] from [map], or from the first nested map value that has it.
Object? lookupField(Map map, String key) {
  if (map.containsKey(key)) return map[key];
  for (final value in map.values) {
    if (value is Map && value.containsKey(key)) return value[key];
  }
  return null;
}

/// Whether [map] (or one of its nested maps) contains [key] at all.
bool hasField(Map map, String key) =>
    map.containsKey(key) ||
    map.values.any((value) => value is Map && value.containsKey(key));

bool? readBool(Object? value) {
  if (value is bool) return value;
  return switch (value is String ? value.trim().toLowerCase() : value) {
    1 || '1' || 'true' => true,
    0 || '0' || 'false' => false,
    _ => null,
  };
}

/// A finite number, from a num or a numeric string ("28.4089000").
double? readDouble(Object? value) {
  final number = switch (value) {
    num n => n.toDouble(),
    String s => double.tryParse(s.trim()),
    _ => null,
  };
  return number != null && number.isFinite ? number : null;
}

int? readInt(Object? value) {
  final number = readDouble(value);
  return number?.round();
}

/// An id from a whole number or a non-blank string.
String? readId(Object? value) {
  if (value is int) return '$value';
  if (value is double && value == value.truncateToDouble()) {
    return '${value.toInt()}';
  }
  if (value is String && value.trim().isNotEmpty) return value.trim();
  return null;
}

String? readText(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

DateTime? readDate(Object? value) =>
    value is String ? DateTime.tryParse(value.trim()) : null;
