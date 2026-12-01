import 'dart:math';

import '../domain/payment.dart';
import '../domain/plan_checkout.dart';
import '../domain/user_subscription.dart';

// The gateway provider moved to payment_providers.dart; re-exported so
// existing imports keep working.
export 'payment_providers.dart' show planPaymentGatewayProvider;

/// DEVELOPMENT/TESTING ONLY — a payment that is simulated on this device.
///
/// It opens nothing (no Razorpay, UPI or banking app), calls no API and
/// charges nothing: it just returns a `DEMO-…` transaction ID. The UI
/// confirms with the user first because [isDemo] is true.
///
/// Isolated from Razorpay: `planPaymentGatewayProvider` only returns it
/// when Razorpay test mode is OFF. A Razorpay build never falls back to it.
class LocalDemoPaymentGateway implements PlanPaymentGateway {
  LocalDemoPaymentGateway(this._clock, {Random? random})
    : _random = random ?? Random();

  final DateTime Function() _clock;
  final Random _random;

  @override
  String get source => localDemoPaymentSource;

  @override
  bool get isDemo => true;

  @override
  Future<PaymentResult> pay(CheckoutPlan plan, {required int userId}) async {
    final stamp = _clock().toUtc().millisecondsSinceEpoch;
    final suffix = _random
        .nextInt(0x10000)
        .toRadixString(16)
        .padLeft(4, '0')
        .toUpperCase();
    return PaymentConfirmed(transactionId: 'DEMO-$stamp-$suffix');
  }
}
