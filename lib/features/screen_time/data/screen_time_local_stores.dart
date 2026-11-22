import 'dart:convert';

import '../../../core/storage/local_store.dart';
import '../domain/screen_time.dart';
import '../domain/screen_time_access.dart';

/// The signed-in user's Screen Time consent, on this device only.
///
/// Loaded explicitly (not restored in the background) so the screen never
/// flashes the consent card before the saved answer is known.
class ScreenTimeConsentRepository {
  ScreenTimeConsentRepository(this._store, this._userId);

  final LocalStore _store;
  final int? _userId;

  String? get _key =>
      _userId == null ? null : 'eyye24_local_screen_time_consent_$_userId';

  Future<ScreenTimeConsent> load() async {
    final key = _key;
    if (key == null) return ScreenTimeConsent.none;
    // A storage read that never answers must not leave the screen spinning:
    // fall back to "not consented" (the safe default — it just asks again).
    final raw = await _store
        .read(key)
        .timeout(const Duration(seconds: 5), onTimeout: () => null);
    if (raw == null) return ScreenTimeConsent.none;
    try {
      return ScreenTimeConsent.fromJson(
        (jsonDecode(raw) as Map).cast<String, dynamic>(),
      );
    } catch (_) {
      return ScreenTimeConsent.none;
    }
  }

  Future<ScreenTimeConsent> grant(DateTime at) =>
      _save(ScreenTimeConsent(grantedAt: at));

  Future<ScreenTimeConsent> withdraw(DateTime at) =>
      _save(ScreenTimeConsent(withdrawnAt: at));

  Future<ScreenTimeConsent> _save(ScreenTimeConsent consent) async {
    final key = _key;
    if (key != null) await _store.write(key, jsonEncode(consent.toJson()));
    return consent;
  }
}

/// The last report read from this device, so the dashboard can show it
/// (marked stale) when a refresh fails, and so a future backend sync has
/// a local source. Deleted when consent is withdrawn. Never contains sample
/// data.
class ScreenTimeSnapshotStore {
  ScreenTimeSnapshotStore(this._store, this._userId);

  final LocalStore _store;
  final int? _userId;

  String? get _key =>
      _userId == null ? null : 'eyye24_local_screen_time_snapshot_$_userId';

  Future<ScreenTimeReport?> load() async {
    final key = _key;
    if (key == null) return null;
    final raw = await _store.read(key);
    if (raw == null) return null;
    try {
      return ScreenTimeReport.fromJson(
        (jsonDecode(raw) as Map).cast<String, dynamic>(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> save(ScreenTimeReport report) async {
    final key = _key;
    if (key == null || report.isSample) return;
    await _store.write(key, jsonEncode(report.toJson()));
  }

  Future<void> clear() async {
    final key = _key;
    if (key != null) await _store.delete(key);
  }
}
