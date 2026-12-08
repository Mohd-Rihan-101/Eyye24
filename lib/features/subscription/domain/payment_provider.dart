/// Which payment provider plan purchases use in this build.
enum PaymentProvider {
  /// The labelled on-device demo (no money, no external app). Development
  /// builds only, when Razorpay test mode is not switched on. NEVER chosen
  /// for `APP_ENV=production` (see [resolvePaymentProvider]).
  localDemo,

  /// Razorpay Standard Checkout with the key the backend returns from
  /// create-order. Which key prefixes are accepted depends on the build
  /// (see `allowedRazorpayKeyPrefixes`): `rzp_test_` only outside
  /// production; `rzp_live_` only in production.
  razorpay,

  /// Payments cannot run in this build (unsupported platform). Purchases
  /// are refused visibly — never silently replaced by the demo.
  unavailable,
}

/// Picks the provider. Pure, so the distribution rules are unit-tested.
///
///  1. `APP_ENV=production` -> [PaymentProvider.razorpay] on Android/iOS,
///     otherwise [PaymentProvider.unavailable]. The demo is NEVER reachable
///     in production, whatever `EYYE24_RAZORPAY_TEST` says: Razorpay is the
///     only payment path and only the backend's `is_active` makes a plan
///     active.
///  2. Not production, Razorpay test mode not requested ->
///     [PaymentProvider.localDemo] (labelled demo for development).
///  3. Not production, requested on a platform the plugin doesn't support
///     (web, desktop) -> unavailable.
///  4. Otherwise -> [PaymentProvider.razorpay] (test keys only).
///
/// In production the Razorpay path accepts live keys only (see
/// [allowedRazorpayKeyPrefixes]).
PaymentProvider resolvePaymentProvider({
  required bool razorpayTestRequested,
  required bool isProduction,
  required bool isSupportedPlatform,
}) {
  if (isProduction) {
    return isSupportedPlatform
        ? PaymentProvider.razorpay
        : PaymentProvider.unavailable;
  }
  if (!razorpayTestRequested) return PaymentProvider.localDemo;
  if (!isSupportedPlatform) return PaymentProvider.unavailable;
  return PaymentProvider.razorpay;
}

/// Razorpay key-id prefixes this build accepts from the backend's
/// create-order `data.key`, and for a pending order stored on the device.
/// Production: LIVE only — a `rzp_test_` key there would open a test
/// checkout and could pass a test payment off as a real one, so it is
/// refused before checkout with [paymentsUnavailableMessage]. Every other
/// build: test only. Any other prefix is always refused. Pure, so it is
/// unit-tested.
List<String> allowedRazorpayKeyPrefixes({required bool isProduction}) =>
    isProduction ? const ['rzp_live_'] : const ['rzp_test_'];

/// Shown when the backend's key is not one this build may use (in
/// production: anything but a live key). Fixed text — never the server's.
const String paymentsUnavailableMessage =
    'Payments are temporarily unavailable. No payment was taken. Please '
    'try again later.';
