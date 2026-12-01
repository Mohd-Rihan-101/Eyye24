import 'subscription_plan.dart';
import 'user_subscription.dart';

/// Payment methods offered on the Payment screen. Razorpay Checkout
/// supports all four; mapping each to Razorpay's `method` value happens in
/// the (not yet implemented) payment service, not here.
enum PaymentMethod {
  upi('UPI'),
  card('Card'),
  netBanking('Net Banking'),
  wallet('Wallet');

  const PaymentMethod(this.label);
  final String label;
}

/// Everything the payment layer needs to start a checkout.
class PaymentRequest {
  const PaymentRequest({
    required this.plan,
    required this.cycle,
    required this.amountRupees,
    required this.method,
  });

  final PlanType plan;
  final BillingCycle cycle;
  final int amountRupees;
  final PaymentMethod method;

  /// Razorpay amounts are in the smallest currency unit (paise).
  int get amountPaise => amountRupees * 100;
}

/// Outcome of a real checkout. Only the payment layer creates these, and a
/// [PaymentConfirmed] must only ever come from the backend's payment
/// verification — never from the client alone.
sealed class PaymentResult {
  const PaymentResult();
}

final class PaymentConfirmed extends PaymentResult {
  const PaymentConfirmed({required this.transactionId, this.subscription});

  /// The verified transaction/payment ID returned by the backend.
  final String transactionId;

  /// The subscription exactly as the backend reports it after verifying
  /// the payment (start, expiry, member limit). Set by server-verified
  /// gateways (Razorpay); null for the local demo, whose subscription is
  /// created on the device.
  final UserSubscription? subscription;
}

/// The payment may have gone through but the backend has not confirmed it
/// yet (verification unreachable, order still processing). Nothing is
/// activated; the order is kept for reconciliation and the subscription
/// status is re-read from the backend later.
final class PaymentPending extends PaymentResult {
  const PaymentPending(this.message);
  final String message;
}

final class PaymentFailed extends PaymentResult {
  const PaymentFailed(this.message);
  final String message;
}

final class PaymentCancelled extends PaymentResult {
  const PaymentCancelled();
}

/// The backend answered 401: the session has expired. The caller clears
/// the session (the router then returns to Login). Any pending order is
/// kept for reconciliation after the user signs in again.
final class PaymentUnauthorized extends PaymentResult {
  const PaymentUnauthorized();
}
