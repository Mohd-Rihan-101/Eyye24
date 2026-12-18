import 'dart:convert';

import '../../../core/storage/local_store.dart';

/// What the backend told this installation when it registered for a user:
/// the backend device id, and the FCM token it was registered with.
class DeviceRegistration {
  const DeviceRegistration({
    required this.deviceId,
    required this.token,
    this.registeredAt,
  });

  final String deviceId;

  /// Kept only to tell whether the current FCM token is already registered
  /// (so no call is repeated on every app start). Lives in secure storage
  /// like the access token; never logged.
  final String token;

  /// When the backend accepted it (UTC), as recorded by this device. Null
  /// for records written before this was recorded.
  final DateTime? registeredAt;

  @override
  String toString() => 'DeviceRegistration(deviceId: $deviceId)';
}

/// Remembers, per user, which backend device record belongs to THIS
/// installation, so logout can delete exactly that record — even after an
/// app restart — and never another device of the account.
///
/// Stored through [LocalStore] (`flutter_secure_storage`). Keyed by user id:
/// after an account switch the previous user's record stays untouched until
/// that user signs in again on this device and it can be cleaned up with
/// their own bearer token.
class DeviceRegistrationStore {
  DeviceRegistrationStore(this._store);

  final LocalStore _store;

  String _key(int userId) => 'eyye24_push_device_$userId';

  /// Null when nothing (readable) is stored for [userId].
  Future<DeviceRegistration?> read(int userId) async {
    final raw = await _store.read(_key(userId));
    if (raw == null) return null;
    try {
      final json = (jsonDecode(raw) as Map).cast<String, dynamic>();
      final deviceId = json['device_id'];
      final token = json['token'];
      if (deviceId is! String || deviceId.isEmpty || token is! String) {
        return null;
      }
      final at = json['registered_at'];
      return DeviceRegistration(
        deviceId: deviceId,
        token: token,
        registeredAt: at is String ? DateTime.tryParse(at)?.toUtc() : null,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> write(int userId, DeviceRegistration registration) => _store
      .write(
        _key(userId),
        jsonEncode({
          'device_id': registration.deviceId,
          'token': registration.token,
          if (registration.registeredAt != null)
            'registered_at': registration.registeredAt!
                .toUtc()
                .toIso8601String(),
        }),
      );

  Future<void> delete(int userId) => _store.delete(_key(userId));
}
