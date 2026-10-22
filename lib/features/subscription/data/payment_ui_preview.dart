import 'package:flutter/foundation.dart';

/// TEMPORARY — development UI preview of the payment flow.
///
/// While no real payment integration exists (see `PaymentRepository`),
/// debug/profile builds let "Pay Now" continue to the Payment Success
/// screen after a short simulated wait so the screens can be reviewed.
/// That screen is then explicitly marked as a preview: no payment is
/// processed, nothing is charged, no subscription is activated, and no
/// transaction ID is shown.
///
/// Release builds never take this path. Delete this file (and its uses in
/// `SubscriptionFlowController`) once the Razorpay integration lands.
const bool paymentUiPreviewEnabled = !kReleaseMode;

/// Simulated wait so the Pay Now loading state is visible in the preview.
const Duration paymentUiPreviewDelay = Duration(milliseconds: 1200);
