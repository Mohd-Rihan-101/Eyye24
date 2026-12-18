import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../data/local_subscription_repository.dart';
import '../../data/payment_providers.dart';
import '../../data/pending_payment_store.dart';
import '../../domain/payment.dart';
import '../../domain/user_subscription.dart';
import '../../domain/plan_option.dart';
import 'plan_access_provider.dart';
import 'subscription_status_provider.dart';

enum PlanPurchaseOutcome {
  /// Paid and the subscription is active (demo: saved on the device;
  /// Razorpay: confirmed by the backend).
  activated,

  /// The gateway was closed without paying; nothing activated.
  cancelled,

  /// See [PlanPurchaseState.error]; nothing activated.
  failed,

  /// The backend has not confirmed the outcome yet; nothing activated.
  /// See [PlanPurchaseState.notice].
  pending,

  /// Already processing; this call was ignored.
  busy,

  /// create-order said 409 "An active subscription already exists." and
  /// the refreshed `GET /subscriptions/current` confirms an active plan
  /// (e.g. bought on the website). Nothing was paid here; not an error.
  alreadyActive,
}

class PlanPurchaseState {
  const PlanPurchaseState({
    this.isProcessing = false,
    this.error,
    this.notice,
    this.isPending = false,
    this.isAlreadyActive = false,
    this.lastPaymentWasTest = false,
  });

  final bool isProcessing;
  final String? error;

  /// Non-error information: a cancelled checkout, a payment awaiting
  /// backend confirmation, or an already-active plan.
  final String? notice;

  /// A payment awaits backend confirmation — offer "Check status", and
  /// warn against paying twice.
  final bool isPending;

  /// The account already has an active plan (409 from create-order,
  /// confirmed by the server): Pay Now is not offered.
  final bool isAlreadyActive;

  /// The payment that just activated the plan used a Razorpay TEST key
  /// (`rzp_test_`): the success screen shows its test-mode texts. False for
  /// a live key.
  final bool lastPaymentWasTest;
}

/// Buys a [PlanOption] for the signed-in account through
/// [planPaymentGatewayProvider]. Only a [PaymentConfirmed] activates
/// anything:
///  * from a server-verified gateway (Razorpay) it carries the backend's
///    subscription, which is published exactly as received — nothing is
///    computed or saved on the device;
///  * from the local demo it has no subscription, so one is created and
///    saved on this device, as before.
/// Selecting a plan, cancelling, failing or pending never activates.
class PlanPurchaseController extends Notifier<PlanPurchaseState> {
  @override
  PlanPurchaseState build() => const PlanPurchaseState();

  Future<PlanPurchaseOutcome> purchase(PlanOption option) async {
    if (state.isProcessing) return PlanPurchaseOutcome.busy;
    final userId = ref.read(authSessionProvider).user?.id;
    if (userId == null) {
      return _fail('Your session has ended. Please log in again.');
    }
    // Only a Safe Circle admin may START a purchase (unknown role = no).
    // Checked before the gateway, so nothing is ordered or opened. Settling
    // a payment already made ([checkStatus]) is never blocked by the role.
    if (ref.read(planAccessProvider) != PlanAccess.admin) {
      return _fail(planManagedByAdminText);
    }
    state = const PlanPurchaseState(isProcessing: true);

    if (await hasActiveSubscription(ref)) {
      return _fail('You already have an active plan.');
    }

    final gateway = ref.read(planPaymentGatewayProvider);
    PaymentResult result;
    try {
      result = await gateway.pay(option.checkoutPlan, userId: userId);
    } catch (_) {
      result = const PaymentFailed(
        'Payment could not be completed. Please try again.',
      );
    }
    if (!ref.mounted) return PlanPurchaseOutcome.failed;

    switch (result) {
      case PaymentCancelled():
        ref.invalidate(pendingPaymentOrderProvider);
        state = const PlanPurchaseState(
          notice: 'Payment cancelled. No money was taken — you can try again.',
        );
        return PlanPurchaseOutcome.cancelled;
      case PaymentFailed(:final message):
        // A stored order (e.g. one refused at verification) may still need
        // reconciling: refresh what Payment shows about it.
        ref.invalidate(pendingPaymentOrderProvider);
        return _fail(message);
      case PaymentPending(:final message):
        // The order is kept by the gateway; the status is re-read from the
        // backend on the next check / launch.
        ref.invalidate(pendingPaymentOrderProvider);
        state = PlanPurchaseState(notice: message, isPending: true);
        return PlanPurchaseOutcome.pending;
      case PaymentUnauthorized():
        // 401: clear the session; the router returns to Login. A pending
        // order stays saved for this account and is reconciled after the
        // next sign-in.
        state = const PlanPurchaseState(
          error: 'Your session has ended. Please log in again.',
        );
        await ref.read(authSessionProvider.notifier).expireSession();
        return PlanPurchaseOutcome.failed;
      case PaymentAlreadyActive():
        // 409 from create-order: no order was made. Re-read the server's
        // subscription (the only source of truth) instead of an error.
        return _refreshAfterAlreadyActive();
      case PaymentConfirmed(:final subscription?, :final isTestMode):
        // Server-verified: the backend's own record. Never saved locally.
        if (subscription.userId != userId ||
            !subscription.isActiveFor(
              userId,
              ref.read(subscriptionClockProvider)(),
            )) {
          return _fail('Your plan could not be confirmed. Please try again.');
        }
        _publish(userId, subscription);
        ref.invalidate(pendingPaymentOrderProvider);
        state = PlanPurchaseState(lastPaymentWasTest: isTestMode);
        return PlanPurchaseOutcome.activated;
      case PaymentConfirmed(:final transactionId):
        if (gateway.source == razorpayPaymentSource) {
          // A Razorpay confirmation without the backend's subscription
          // must never become a device-made one.
          return _fail('Your plan could not be confirmed. Please try again.');
        }
        final subscription = UserSubscription.activate(
          userId: userId,
          plan: option.checkoutPlan,
          transactionId: transactionId,
          confirmedAt: ref.read(subscriptionClockProvider)(),
          source: gateway.source,
        );
        final saved = await ref
            .read(localSubscriptionRepositoryProvider)
            .save(subscription);
        if (!ref.mounted) return PlanPurchaseOutcome.failed;
        if (!saved) {
          return _fail(
            'Your plan could not be saved on this device. Please try again.',
          );
        }
        _publish(userId, subscription);
        state = const PlanPurchaseState();
        return PlanPurchaseOutcome.activated;
    }
  }

  /// Re-reads the subscription (reconciling any pending order) from the
  /// source of truth. [PlanPurchaseOutcome.activated] once it is active.
  Future<PlanPurchaseOutcome> checkStatus() async {
    if (state.isProcessing) return PlanPurchaseOutcome.busy;
    final previous = state;
    state = PlanPurchaseState(
      isProcessing: true,
      notice: previous.notice,
      isPending: previous.isPending,
    );
    // Whether the order being settled used a test key — read before the
    // reconciliation clears it. Only its public key id is consulted.
    final userId = ref.read(authSessionProvider).user?.id;
    final pending = userId == null
        ? null
        : await ref.read(pendingPaymentStoreProvider).read(userId);
    if (!ref.mounted) return PlanPurchaseOutcome.failed;
    final wasTest = pending?.toOrder().isTestKey ?? false;
    ref.invalidate(subscriptionStatusProvider);
    final active = await hasActiveSubscription(ref);
    if (!ref.mounted) return PlanPurchaseOutcome.failed;
    ref.invalidate(pendingPaymentOrderProvider);
    if (active) {
      state = PlanPurchaseState(lastPaymentWasTest: wasTest);
      return PlanPurchaseOutcome.activated;
    }
    state = const PlanPurchaseState(
      notice:
          'Your plan is not active yet. If you completed a payment, it may '
          'take a few minutes to be confirmed — please don’t pay again.',
      isPending: true,
    );
    return PlanPurchaseOutcome.pending;
  }

  /// After a 409 from create-order: re-reads `GET /subscriptions/current`.
  /// Active -> a calm notice and [PlanPurchaseOutcome.alreadyActive];
  /// not (yet) active -> treated like a pending confirmation. Never an
  /// error, never a retry of create-order.
  Future<PlanPurchaseOutcome> _refreshAfterAlreadyActive() async {
    ref.invalidate(subscriptionStatusProvider);
    final active = await hasActiveSubscription(ref);
    if (!ref.mounted) return PlanPurchaseOutcome.failed;
    ref.invalidate(pendingPaymentOrderProvider);
    if (active) {
      state = const PlanPurchaseState(
        notice:
            'You already have an active plan, so no payment is needed. '
            'Your subscription has been refreshed.',
        isAlreadyActive: true,
      );
      return PlanPurchaseOutcome.alreadyActive;
    }
    state = const PlanPurchaseState(
      notice:
          'Your account already has a plan being set up. Please check its '
          'status in a moment — no payment was taken.',
      isPending: true,
    );
    return PlanPurchaseOutcome.pending;
  }

  void clearError() => state = const PlanPurchaseState();

  /// Only publish it if the same account is still signed in.
  void _publish(int userId, UserSubscription subscription) {
    if (ref.read(authSessionProvider).user?.id == userId) {
      ref.read(subscriptionStatusProvider.notifier).replace(subscription);
    }
  }

  PlanPurchaseOutcome _fail(String message) {
    state = PlanPurchaseState(error: message);
    return PlanPurchaseOutcome.failed;
  }
}

final planPurchaseProvider =
    NotifierProvider<PlanPurchaseController, PlanPurchaseState>(
      PlanPurchaseController.new,
    );
