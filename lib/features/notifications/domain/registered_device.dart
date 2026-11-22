/// One of the signed-in user's push devices: an item of `GET /devices`'s
/// `data` list.
///
/// Fields as in the confirmed Postman response (2026-10-20): `id`,
/// `device_id`, `device_name`, `platform`, `app_version`, `is_active`,
/// `last_seen_at`. Anything else the backend adds — in particular an
/// `fcm_token` — is ignored and never kept.
class RegisteredDevice {
  const RegisteredDevice({
    required this.id,
    required this.deviceId,
    this.deviceName,
    this.platform,
    this.appVersion,
    this.isActive,
    this.lastSeenAt,
  });

  /// The backend's database id (`user_devices.id`), the one
  /// `DELETE /devices/{id}` takes. Not the installation id.
  final String id;

  /// The installation id the device registered with (`device_id`).
  final String deviceId;

  final String? deviceName;
  final String? platform;
  final String? appVersion;

  /// Null when the backend did not report it.
  final bool? isActive;

  /// UTC. Null when the backend has no value.
  final DateTime? lastSeenAt;

  /// Throws [FormatException] for a missing `id`/`device_id` or a field of
  /// the wrong type. Optional fields may be null or absent; empty strings
  /// are treated as absent.
  factory RegisteredDevice.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (!((id is int && id > 0) || (id is String && id.trim().isNotEmpty))) {
      throw const FormatException('device.id');
    }
    final deviceId = _string(json['device_id'], 'device_id');
    if (deviceId == null) throw const FormatException('device.device_id');
    final isActive = json['is_active'];
    if (isActive != null && isActive is! bool) {
      throw const FormatException('device.is_active');
    }
    return RegisteredDevice(
      id: '$id'.trim(),
      deviceId: deviceId,
      deviceName: _string(json['device_name'], 'device_name'),
      platform: _string(json['platform'], 'platform'),
      appVersion: _string(json['app_version'], 'app_version'),
      isActive: isActive as bool?,
      lastSeenAt: _time(json['last_seen_at']),
    );
  }

  @override
  String toString() => 'RegisteredDevice(id: $id)';
}

String? _string(Object? value, String field) {
  if (value == null) return null;
  if (value is! String) throw FormatException('device.$field');
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// ISO 8601; a timestamp without a zone is read as UTC (the backend's dates
/// are UTC).
DateTime? _time(Object? value) {
  if (value == null) return null;
  final parsed = value is String ? DateTime.tryParse(value.trim()) : null;
  if (parsed == null) throw const FormatException('device.last_seen_at');
  if (parsed.isUtc) return parsed;
  return DateTime.utc(
    parsed.year,
    parsed.month,
    parsed.day,
    parsed.hour,
    parsed.minute,
    parsed.second,
    parsed.millisecond,
    parsed.microsecond,
  );
}
