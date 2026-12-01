/// Which payment provider plan purchases use in this build.
enum PaymentProvider {
  /// The labelled on-device demo (no money, no external app). The default
  /// when Razorpay test mode is not switched on.
  localDemo,

  /// Razorpay Standard Checkout in TEST MODE (internal builds only).
  razorpayTest,

  /// Razorpay test mode was requested but is not allowed in this build
  /// (production environment or unsupported platform). Purchases are
  /// refused visibly — never silently replaced by the demo.
  unavailable,
}

/// Picks the provider. Pure, so the distribution rules are unit-tested.
///
///  1. Razorpay test mode not requested -> [PaymentProvider.localDemo]
///     (unchanged behaviour).
///  2. Requested in a production environment -> unavailable: a store build
///     must not carry a Razorpay digital-subscription checkout until the
///     Play / App Store billing rules have been cleared.
///  3. Requested on a platform the plugin doesn't support (web, desktop)
///     -> unavailable.
///  4. Otherwise -> [PaymentProvider.razorpayTest].
PaymentProvider resolvePaymentProvider({
  required bool razorpayTestRequested,
  required bool isProduction,
  required bool isSupportedPlatform,
}) {
  if (!razorpayTestRequested) return PaymentProvider.localDemo;
  if (isProduction || !isSupportedPlatform) return PaymentProvider.unavailable;
  return PaymentProvider.razorpayTest;
}
