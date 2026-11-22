import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../data/local_demo_payment_gateway.dart';
import '../../data/local_subscription_repository.dart';
import '../../domain/payment.dart';
import '../../domain/user_subscription.dart';
import '../models/plan_option.dart';
import 'subscription_status_provider.dart';

enum PlanPurchaseOutcome {
  /// Paid and the subscription is saved and active.
  activated,

  /// The gateway was closed without paying; nothing saved.
  cancelled,

  /// See [PlanPurchaseState.error]; nothing activated.
  failed,

  /// Already processing; this call was ignored.
  busy,
}

class PlanPurchaseState {
  const PlanPurchaseState({this.isProcessing = false, this.error});

  final bool isProcessing;
  final String? error;
}

/// Buys a [PlanOption] for the signed-in account: pays through
/// [planPaymentGatewayProvider], then — only on [PaymentConfirmed] —
/// activates and saves the subscription. Selecting a plan, cancelling or a
/// failed payment never saves anything.
///
/// Gateway-agnostic: swapping the demo gateway for Razorpay doesn't change
/// this class.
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
        state = const PlanPurchaseState();
        return PlanPurchaseOutcome.cancelled;
      case PaymentFailed(:final message):
        return _fail(message);
      case PaymentConfirmed(:final transactionId):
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
        // Only publish it if the same account is still signed in.
        if (ref.read(authSessionProvider).user?.id == userId) {
          ref.read(subscriptionStatusProvider.notifier).replace(subscription);
        }
        state = const PlanPurchaseState();
        return PlanPurchaseOutcome.activated;
    }
  }

  void clearError() => state = const PlanPurchaseState();

  PlanPurchaseOutcome _fail(String message) {
    state = PlanPurchaseState(error: message);
    return PlanPurchaseOutcome.failed;
  }
}

final planPurchaseProvider =
    NotifierProvider<PlanPurchaseController, PlanPurchaseState>(
      PlanPurchaseController.new,
    );
