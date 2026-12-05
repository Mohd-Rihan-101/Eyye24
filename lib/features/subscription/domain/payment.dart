import 'user_subscription.dart';

/// Outcome of a real checkout. Only the payment layer creates these, and a
/// [PaymentConfirmed] must only ever come from the backend's payment
/// verification — never from the client alone.
sealed class PaymentResult {
  const PaymentResult();
}

final class PaymentConfirmed extends PaymentResult {
  const PaymentConfirmed({
    required this.transactionId,
    this.subscription,
    this.isTestMode = false,
  });

  /// The verified transaction/payment ID returned by the backend.
  final String transactionId;

  /// The subscription exactly as the backend reports it after verifying
  /// the payment (start, expiry, member limit). Set by server-verified
  /// gateways (Razorpay); null for the local demo, whose subscription is
  /// created on the device.
  final UserSubscription? subscription;

  /// Paid with a Razorpay TEST key (`rzp_test_`): no real money moved, and
  /// the success screen says so. False for a live key.
  final bool isTestMode;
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

/// `POST /create-order` answered 409 "An active subscription already
/// exists." (e.g. the plan was bought on the website or another device). No
/// order was created and nothing is retried; the caller re-reads
/// `GET /subscriptions/current` instead of showing an error.
final class PaymentAlreadyActive extends PaymentResult {
  const PaymentAlreadyActive();
}
