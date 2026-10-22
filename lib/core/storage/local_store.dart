import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Small on-device string store for local preferences and demo data.
///
/// Persistence here is best-effort: a failed read returns null and a failed
/// write is dropped, so the app keeps working from in-memory state. Nothing
/// stored through this is ever sent to a backend.
abstract class LocalStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Backed by `flutter_secure_storage` — the storage package the project
/// already depends on — so no new dependency is needed.
class SecureLocalStore implements LocalStore {
  SecureLocalStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } catch (_) {}
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (_) {}
  }
}

final localStoreProvider = Provider<LocalStore>((ref) => SecureLocalStore());
