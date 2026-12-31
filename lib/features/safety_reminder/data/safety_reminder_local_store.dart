import 'dart:convert';
import 'dart:math';

import '../../../core/storage/local_store.dart';
import '../domain/safety_reminder.dart';

/// A check-in the user pressed that the server has not confirmed yet.
///
/// [uuid] is generated once per button press and sent with every retry of
/// that press, so the server records it at most once.
class PendingCheckIn {
  const PendingCheckIn({required this.uuid, required this.pressedAt});

  final String uuid;

  /// Device time of the press. Only shown to the user; the server's own
  /// `checked_in_at` is when the request arrives.
  final DateTime pressedAt;

  Map<String, dynamic> toJson() => {
    'uuid': uuid,
    'pressed_at': pressedAt.toUtc().toIso8601String(),
  };

  static PendingCheckIn? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final uuid = json['uuid'];
    final at = json['pressed_at'];
    final pressedAt = at is String ? DateTime.tryParse(at) : null;
    if (uuid is! String || !isUuidV4(uuid) || pressedAt == null) return null;
    return PendingCheckIn(uuid: uuid, pressedAt: pressedAt.toLocal());
  }
}

/// On-device copies, per signed-in user:
///  * the last reminder state the SERVER returned, shown (marked as
///    offline) when the server cannot be reached, so Home does not fall back
///    to "Set your first reminder" after a restart without a connection;
///  * the queued [PendingCheckIn], sent again when the app is back online.
///
/// Best-effort like every [LocalStore] use: a failed read is "nothing
/// stored".
class SafetyReminderLocalStore {
  SafetyReminderLocalStore(this._store);

  final LocalStore _store;

  static String _cacheKey(int userId) => 'eyye24_safety_reminder_$userId';
  static String _pendingKey(int userId) =>
      'eyye24_safety_reminder_pending_checkin_$userId';

  Future<SafetyReminder?> readCached(int userId) async {
    final raw = await _store.read(_cacheKey(userId));
    if (raw == null) return null;
    try {
      return SafetyReminder.fromCacheJson(
        (jsonDecode(raw) as Map).cast<String, dynamic>(),
      );
    } catch (_) {
      return null; // Unreadable (e.g. an older build): nothing cached.
    }
  }

  Future<void> writeCached(int userId, SafetyReminder reminder) =>
      _store.write(_cacheKey(userId), jsonEncode(reminder.toCacheJson()));

  Future<PendingCheckIn?> readPending(int userId) async {
    final raw = await _store.read(_pendingKey(userId));
    if (raw == null) return null;
    try {
      return PendingCheckIn.tryFromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  Future<void> writePending(int userId, PendingCheckIn pending) =>
      _store.write(_pendingKey(userId), jsonEncode(pending.toJson()));

  Future<void> clearPending(int userId) => _store.delete(_pendingKey(userId));
}

/// A random (version 4) UUID, lower case, from a secure random source. The
/// project has no `uuid` package; this is all the check-in needs.
String generateUuidV4([Random? random]) {
  final rng = random ?? Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
  bytes[8] = (bytes[8] & 0x3f) | 0x80; // RFC 4122 variant
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

bool isUuidV4(String value) => _uuidV4.hasMatch(value);

final _uuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);
