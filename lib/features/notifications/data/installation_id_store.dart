import 'dart:math';

import '../../../core/storage/local_store.dart';

/// A random id for THIS installation of the app, sent as `device_id` in
/// `POST /devices/register` (the backend's installation id; the Postman
/// collection's example is `eyye24-android-test-001`).
///
/// Generated once, kept in [LocalStore] (secure storage) and reused for
/// every account that signs in on this installation. It is not a hardware
/// id and contains nothing about the user or the device. Uninstalling the
/// app (or clearing its data) produces a new one.
class InstallationIdStore {
  InstallationIdStore(this._store, {Random? random})
    : _random = random ?? Random.secure();

  final LocalStore _store;
  final Random _random;
  Future<String>? _id;

  static const storageKey = 'eyye24_installation_id';

  /// Same value for the lifetime of the installation. Concurrent first calls
  /// share one generated id.
  Future<String> read({required String platform}) =>
      _id ??= _readOrCreate(platform);

  /// The stored id, or null if none has been generated yet. Never creates
  /// one — for telling which listed device is this installation.
  Future<String?> readExisting() async {
    final pending = _id;
    if (pending != null) return pending;
    final stored = await _store.read(storageKey);
    return stored == null || stored.isEmpty ? null : stored;
  }

  Future<String> _readOrCreate(String platform) async {
    final stored = await _store.read(storageKey);
    if (stored != null && stored.isNotEmpty) return stored;
    final hex = [
      for (var i = 0; i < 16; i++)
        _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    final id = 'eyye24-$platform-$hex';
    await _store.write(storageKey, id);
    return id;
  }
}
