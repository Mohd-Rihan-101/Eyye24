import 'payment.dart';

/// What a payment gateway needs to know about the plan being bought.
class CheckoutPlan {
  const CheckoutPlan({
    required this.id,
    required this.name,
    required this.amountPaise,
    required this.durationDays,
    required this.totalUsers,
  });

  final String id;
  final String name;

  /// Smallest currency unit, as Razorpay expects.
  final int amountPaise;
  final int durationDays;
  final int totalUsers;
}

/// Takes the payment for one plan. Activating the subscription afterwards
/// is not the gateway's job (see `PlanPurchaseController`).
///
/// Today the only implementation is `LocalDemoPaymentGateway`. A Razorpay
/// implementation (backend order -> Razorpay Checkout -> backend signature
/// verification) replaces it behind `planPaymentGatewayProvider` without
/// changing the plan UI, the subscription model, expiry or routing.
abstract class PlanPaymentGateway {
  /// Stored as the subscription's `source`, e.g. `local_demo`.
  String get source;

  /// True for the local demo: the UI must label it and confirm first.
  bool get isDemo;

  /// [PaymentConfirmed] carries the transaction ID. A real gateway must
  /// return it only after the backend has verified the payment.
  Future<PaymentResult> pay(CheckoutPlan plan, {required int userId});
}
