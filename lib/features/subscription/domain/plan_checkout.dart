import 'payment.dart';

/// What a payment gateway needs to know about the plan being bought.
class CheckoutPlan {
  const CheckoutPlan({
    required this.planId,
    required this.name,
    required this.amountPaise,
    required this.durationDays,
    required this.totalUsers,
  });

  /// The backend's plan ID from `GET /plans`, sent as `plan_id` to
  /// `POST /create-order`.
  final int planId;
  final String name;

  /// Smallest currency unit, as Razorpay expects. The price the user was
  /// shown: a create-order amount that differs from it stops the purchase.
  final int amountPaise;
  final int durationDays;
  final int totalUsers;
}

/// Takes the payment for one plan. Activating the subscription afterwards
/// is not the gateway's job (see `PlanPurchaseController`).
///
/// Implementations: `LocalDemoPaymentGateway` (default, on-device demo) and
/// `RazorpayTestPaymentGateway` (backend order -> Razorpay Checkout ->
/// backend verification -> `GET /subscriptions/current`).
abstract class PlanPaymentGateway {
  /// Stored as the subscription's `source`, e.g. `local_demo`.
  String get source;

  /// True for the local demo: the UI must label it and confirm first.
  bool get isDemo;

  /// [PaymentConfirmed] carries the transaction ID. A real gateway must
  /// return it only after the backend reports the plan active.
  Future<PaymentResult> pay(CheckoutPlan plan, {required int userId});
}
