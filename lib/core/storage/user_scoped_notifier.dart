import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/presentation/providers/auth_session_controller.dart';
import 'local_store.dart';

/// Base for on-device state that belongs to the signed-in user: local
/// preferences and demo data.
///
/// The state starts from [initial], is restored from [LocalStore] under a
/// key that includes the user id, and is saved on every [commit]. It is
/// dropped from memory whenever the user changes (logout, session expiry,
/// another account), so one account never sees another's local data; each
/// account's copy stays on the device under its own key.
abstract class UserScopedNotifier<T> extends Notifier<T> {
  /// Short unique name used in the storage key.
  String get storageName;

  T get initial;

  T fromJson(Map<String, dynamic> json);

  Map<String, dynamic> toJson(T value);

  int? _userId;
  Object _session = Object();

  /// Set once the state is changed, so a slow restore can't overwrite it.
  bool _changed = false;

  @override
  T build() {
    final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
    _userId = userId;
    _changed = false;
    final session = _session = Object();
    if (userId != null) {
      Future.microtask(() => _restore(session, userId));
    }
    return initial;
  }

  String _key(int userId) => 'eyye24_local_${storageName}_$userId';

  Future<void> _restore(Object session, int userId) async {
    if (!ref.mounted) return;
    final raw = await ref.read(localStoreProvider).read(_key(userId));
    if (raw == null || !ref.mounted) return;
    if (!identical(session, _session) || _changed) return;
    try {
      state = fromJson((jsonDecode(raw) as Map).cast<String, dynamic>());
    } catch (_) {
      // Unreadable (e.g. written by an older build): keep the defaults.
    }
  }

  /// Sets the state and saves it for the signed-in user.
  @protected
  void commit(T value) {
    state = value;
    _changed = true;
    final userId = _userId;
    if (userId == null) return;
    unawaited(
      ref.read(localStoreProvider).write(_key(userId), jsonEncode(toJson(value))),
    );
  }

  /// Back to [initial], and removes the saved copy.
  void reset() {
    state = initial;
    _changed = true;
    final userId = _userId;
    if (userId == null) return;
    unawaited(ref.read(localStoreProvider).delete(_key(userId)));
  }
}
