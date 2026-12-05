import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../data/local_subscription_repository.dart';
import '../../data/payment_providers.dart';
import '../../domain/payment_provider.dart';
import '../../domain/user_subscription.dart';

/// The signed-in account's saved subscription (active or not), or null.
///
/// Rebuilds whenever the signed-in account changes, so it always describes
/// the current account — never the previous one after logout/switching.
/// Whether it is active is time-dependent, so ask [isActiveFor] with the
/// current time from [subscriptionClockProvider] rather than caching it.
class SubscriptionStatusController extends AsyncNotifier<UserSubscription?> {
  @override
  Future<UserSubscription?> build() async {
    final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
    if (userId == null) return null;
    switch (ref.watch(paymentProviderProvider)) {
      case PaymentProvider.localDemo:
        // Never in production: a device-saved demo record must not count
        // as a plan there (only the backend's `is_active` does).
        if (ref.watch(isProductionBuildProvider)) return null;
        // Splash and the router wait on this, so a stalled storage read
        // must not hang the app: after the timeout it counts as "no
        // subscription", which can only lead to Choose Plan.
        return ref
            .read(localSubscriptionRepositoryProvider)
            .read(userId)
            .timeout(_readTimeout, onTimeout: () => null);
      case PaymentProvider.razorpay:
        // Razorpay: the BACKEND's `is_active` is the only source of truth
        // (device-saved demo records are ignored). Reconciles a pending
        // order first. An unreachable server counts as "no subscription" —
        // that can only lead to Choose Plan, never past it. A 401 clears
        // the session (the router then returns to Login).
        try {
          return await ref
              .read(razorpaySubscriptionReconcilerProvider)
              .load(userId)
              .timeout(_serverTimeout);
        } on UnauthorizedException catch (e) {
          if (e.statusCode == 401) {
            // Not awaited here: clearing the session rebuilds this provider,
            // and awaiting that inside its own build would leave callers of
            // `.future` (Splash, the plan prompt) waiting forever. Finish
            // this build with "no subscription" first.
            final session = ref.read(authSessionProvider.notifier);
            scheduleMicrotask(() => session.expireSession().ignore());
          }
          return null;
        } catch (_) {
          return null;
        }
      case PaymentProvider.unavailable:
        return null;
    }
  }

  static const _readTimeout = Duration(seconds: 5);
  static const _serverTimeout = Duration(seconds: 15);

  /// Shows a just-saved subscription without re-reading storage.
  void replace(UserSubscription subscription) =>
      state = AsyncData(subscription);
}

final subscriptionStatusProvider =
    AsyncNotifierProvider<SubscriptionStatusController, UserSubscription?>(
      SubscriptionStatusController.new,
    );

/// Whether the signed-in account's subscription is active right now.
/// Anything unknown (no account, read error) counts as not active, so it
/// can only send a user to Choose Plan, never past it.
///
/// Synchronous when this account's record is already loaded; only while it
/// is still loading does it return a Future.
FutureOr<bool> hasActiveSubscription(Ref ref) {
  final userId = ref.read(authSessionProvider).user?.id;
  if (userId == null) return false;
  bool isActive(UserSubscription? subscription) =>
      subscription?.isActiveFor(
        userId,
        ref.read(subscriptionClockProvider)(),
      ) ??
      false;

  final current = ref.read(subscriptionStatusProvider);
  if (!current.isLoading) {
    if (current.hasError) return false;
    final subscription = current.value;
    // A loaded record always belongs to the current account; the check is
    // only a belt-and-braces guard against a stale value.
    if (subscription == null || subscription.userId == userId) {
      return isActive(subscription);
    }
  }
  return ref
      .read(subscriptionStatusProvider.future)
      .then(isActive, onError: (_) => false);
}
