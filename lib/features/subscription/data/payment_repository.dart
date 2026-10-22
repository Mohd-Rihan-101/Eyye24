import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/payment.dart';

/// Boundary between the subscription UI and real payment processing.
///
/// Razorpay is the confirmed gateway. The intended implementation (NOT
/// built in this phase — no SDK, keys, orders or API calls exist yet):
///
///   SubscriptionFlowController
///     -> PaymentRepository.checkout
///       -> backend "create order" API (server-side Razorpay order)
///       -> Razorpay Checkout SDK (collects the payment on-device)
///       -> backend "verify payment" API (signature verification)
///     <- PaymentConfirmed(transactionId) only after backend verification
///
/// Secrets (key secret, signature checks) belong on the backend only; the
/// app will at most receive a public key id and an order id from it.
abstract class PaymentRepository {
  Future<PaymentResult> checkout(PaymentRequest request);
}

/// Null until the real Razorpay-backed [PaymentRepository] exists. While
/// null, the controller never reports a real payment — see
/// `payment_ui_preview.dart`.
final paymentRepositoryProvider = Provider<PaymentRepository?>((ref) => null);
