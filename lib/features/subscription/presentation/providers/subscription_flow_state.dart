import '../../domain/guardian_contact.dart';
import '../../domain/payment.dart';
import '../../domain/subscription_plan.dart';

/// How the checkout ended — drives what Payment Success may claim.
enum CheckoutCompletion {
  /// Nothing completed yet.
  none,

  /// TEMPORARY development preview: no payment was processed. The success
  /// screen must say so and must not show a transaction ID.
  uiPreview,

  /// A real payment, verified by the backend ([SubscriptionFlowState
  /// .transactionId] is set). Unreachable until Razorpay is connected.
  confirmed,
}

/// In-memory state for the Security & Subscription flow (Uninstall
/// Protection -> Choose Plan -> Payment -> Payment Success).
///
/// Nothing here is persisted or sent to a backend: guardian contacts and
/// the chosen plan live only for the duration of this flow.
class SubscriptionFlowState {
  const SubscriptionFlowState({
    this.firstGuardian,
    this.secondGuardian,
    this.plan = PlanType.individual,
    this.cycle,
    this.paymentMethod,
    this.showPaymentMethodError = false,
    this.isProcessing = false,
    this.paymentError,
    this.completion = CheckoutCompletion.none,
    this.transactionId,
  });

  final GuardianContact? firstGuardian;
  final GuardianContact? secondGuardian;

  final PlanType plan;
  final BillingCycle? cycle;

  final PaymentMethod? paymentMethod;

  /// Pay Now was tapped without a method selected.
  final bool showPaymentMethodError;

  final bool isProcessing;
  final String? paymentError;

  final CheckoutCompletion completion;

  /// Only ever set from a backend-verified [PaymentConfirmed].
  final String? transactionId;

  /// Price for the current selection, or null if incomplete/unconfigured.
  int? get amount => cycle == null ? null : plan.priceFor(cycle!);

  /// A plan with a configured price and a billing cycle is selected.
  bool get canContinueToPayment => amount != null;

  PaymentRequest? get paymentRequest {
    final amount = this.amount;
    final method = paymentMethod;
    if (amount == null || method == null) return null;
    return PaymentRequest(
      plan: plan,
      cycle: cycle!,
      amountRupees: amount,
      method: method,
    );
  }

  SubscriptionFlowState copyWith({
    GuardianContact? firstGuardian,
    GuardianContact? secondGuardian,
    PlanType? plan,
    BillingCycle? cycle,
    PaymentMethod? paymentMethod,
    bool? showPaymentMethodError,
    bool? isProcessing,
    String? paymentError,
    bool clearPaymentError = false,
    CheckoutCompletion? completion,
    String? transactionId,
  }) {
    return SubscriptionFlowState(
      firstGuardian: firstGuardian ?? this.firstGuardian,
      secondGuardian: secondGuardian ?? this.secondGuardian,
      plan: plan ?? this.plan,
      cycle: cycle ?? this.cycle,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      showPaymentMethodError:
          showPaymentMethodError ?? this.showPaymentMethodError,
      isProcessing: isProcessing ?? this.isProcessing,
      paymentError: clearPaymentError
          ? null
          : (paymentError ?? this.paymentError),
      completion: completion ?? this.completion,
      transactionId: transactionId ?? this.transactionId,
    );
  }
}
