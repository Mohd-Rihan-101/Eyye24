import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/local_store.dart';
import '../domain/user_subscription.dart';

/// Saves each account's [UserSubscription] on this device, one record per
/// account under a key that includes the account's server ID — so a
/// different account signing in never sees another account's record, and
/// an account's record is still there when it signs in again.
///
/// Device-local and unverified: for the local demo payment only.
class LocalSubscriptionRepository {
  const LocalSubscriptionRepository(this._store);

  final LocalStore _store;

  static String keyFor(int userId) => 'eyye24_subscription_$userId';

  /// The account's saved subscription, or null if there is none or it is
  /// unreadable (an unreadable record never counts as active).
  Future<UserSubscription?> read(int userId) async {
    final raw = await _store.read(keyFor(userId));
    if (raw == null) return null;
    try {
      final subscription = UserSubscription.fromJson(
        (jsonDecode(raw) as Map).cast<String, dynamic>(),
      );
      return subscription.userId == userId ? subscription : null;
    } catch (_) {
      return null;
    }
  }

  /// Saves [subscription] for its own account and reads it back, because
  /// [LocalStore] drops failed writes silently. False = not saved.
  Future<bool> save(UserSubscription subscription) async {
    final key = keyFor(subscription.userId);
    final raw = jsonEncode(subscription.toJson());
    await _store.write(key, raw);
    return await _store.read(key) == raw;
  }
}

final localSubscriptionRepositoryProvider =
    Provider<LocalSubscriptionRepository>(
      (ref) => LocalSubscriptionRepository(ref.watch(localStoreProvider)),
    );

/// The time source for subscription start/expiry. Overridable in tests.
final subscriptionClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);
