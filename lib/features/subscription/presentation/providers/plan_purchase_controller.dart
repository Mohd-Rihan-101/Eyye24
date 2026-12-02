import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../data/local_subscription_repository.dart';
import '../../data/payment_providers.dart';
import '../../domain/payment.dart';
import '../../domain/user_subscription.dart';
import '../../domain/plan_option.dart';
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
}

class PlanPurchaseState {
  const PlanPurchaseState({
    this.isProcessing = false,
    this.error,
    this.notice,
    this.isPending = false,
  });

  final bool isProcessing;
  final String? error;

  /// Non-error information: a cancelled checkout, or a payment awaiting
  /// backend confirmation.
  final String? notice;

  /// A payment awaits backend confirmation — offer "Check status", and
  /// warn against paying twice.
  final bool isPending;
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
      case PaymentConfirmed(:final subscription?):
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
        state = const PlanPurchaseState();
        return PlanPurchaseOutcome.activated;
      case PaymentConfirmed(:final transactionId):
        if (gateway.source == razorpayTestPaymentSource) {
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
    ref.invalidate(subscriptionStatusProvider);
    final active = await hasActiveSubscription(ref);
    if (!ref.mounted) return PlanPurchaseOutcome.failed;
    ref.invalidate(pendingPaymentOrderProvider);
    if (active) {
      state = const PlanPurchaseState();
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
