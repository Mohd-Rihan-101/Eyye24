import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/payment_repository.dart';
import '../../data/payment_ui_preview.dart';
import '../../domain/guardian_contact.dart';
import '../../domain/payment.dart';
import '../../domain/subscription_plan.dart';
import 'subscription_flow_state.dart';

/// What happened when Pay Now was tapped — the screen navigates on it.
enum PayNowOutcome {
  /// Backend-verified payment ([CheckoutCompletion.confirmed]).
  confirmed,

  /// TEMPORARY development preview — NOT a payment
  /// ([CheckoutCompletion.uiPreview]).
  uiPreview,

  /// No payment method (or no priced plan) selected; nothing started.
  invalid,

  /// Payment failed or is unavailable; see [SubscriptionFlowState.paymentError].
  failed,

  /// The user closed the checkout; stay on Payment.
  cancelled,

  /// Already processing; this tap was ignored.
  busy,
}

/// Owns the Security & Subscription flow state across its four screens.
///
/// UI/state only: no API calls. Payment goes through [PaymentRepository]
/// (null until Razorpay is integrated); until then, only the clearly marked
/// development preview in [payNow] can reach Payment Success.
class SubscriptionFlowController extends Notifier<SubscriptionFlowState> {
  @override
  SubscriptionFlowState build() => const SubscriptionFlowState();

  /// Keeps both guardians for this flow only (not saved anywhere — no
  /// guardian-contacts API exists yet). Callers validate first with
  /// [validateGuardianPair].
  void setGuardians(GuardianContact first, GuardianContact second) {
    state = state.copyWith(firstGuardian: first, secondGuardian: second);
  }

  void selectPlan(PlanType plan) => state = state.copyWith(plan: plan);

  void selectCycle(BillingCycle cycle) => state = state.copyWith(cycle: cycle);

  void selectPaymentMethod(PaymentMethod method) => state = state.copyWith(
    paymentMethod: method,
    showPaymentMethodError: false,
    clearPaymentError: true,
  );

  Future<PayNowOutcome> payNow() async {
    if (state.isProcessing) return PayNowOutcome.busy;
    final request = state.paymentRequest;
    if (request == null) {
      state = state.copyWith(
        showPaymentMethodError: state.paymentMethod == null,
      );
      return PayNowOutcome.invalid;
    }

    state = state.copyWith(isProcessing: true, clearPaymentError: true);

    final repository = ref.read(paymentRepositoryProvider);
    if (repository != null) return _checkout(repository, request);

    if (!paymentUiPreviewEnabled) {
      state = state.copyWith(
        isProcessing: false,
        paymentError: 'Payments are not available yet. Please try again later.',
      );
      return PayNowOutcome.failed;
    }

    // TEMPORARY development UI preview (see payment_ui_preview.dart): no
    // payment is processed and no transaction ID is produced.
    await Future<void>.delayed(paymentUiPreviewDelay);
    if (!ref.mounted) return PayNowOutcome.uiPreview;
    state = state.copyWith(
      isProcessing: false,
      completion: CheckoutCompletion.uiPreview,
    );
    return PayNowOutcome.uiPreview;
  }

  Future<PayNowOutcome> _checkout(
    PaymentRepository repository,
    PaymentRequest request,
  ) async {
    PaymentResult result;
    try {
      result = await repository.checkout(request);
    } catch (_) {
      result = const PaymentFailed(
        'Payment could not be completed. Please try again.',
      );
    }
    if (!ref.mounted) return PayNowOutcome.failed;
    switch (result) {
      case PaymentConfirmed(:final transactionId):
        state = state.copyWith(
          isProcessing: false,
          completion: CheckoutCompletion.confirmed,
          transactionId: transactionId,
        );
        return PayNowOutcome.confirmed;
      case PaymentFailed(:final message):
      // Not confirmed by the backend: never a success here.
      case PaymentPending(:final message):
        state = state.copyWith(isProcessing: false, paymentError: message);
        return PayNowOutcome.failed;
      case PaymentCancelled():
        state = state.copyWith(isProcessing: false);
        return PayNowOutcome.cancelled;
      case PaymentUnauthorized():
        state = state.copyWith(
          isProcessing: false,
          paymentError: 'Your session has ended. Please log in again.',
        );
        return PayNowOutcome.failed;
    }
  }

  /// Clears the whole flow (e.g. when leaving Payment Success).
  void reset() => state = const SubscriptionFlowState();
}

/// Kept alive (not auto-disposed) because the state spans four routes.
final subscriptionFlowProvider =
    NotifierProvider<SubscriptionFlowController, SubscriptionFlowState>(
      SubscriptionFlowController.new,
    );
