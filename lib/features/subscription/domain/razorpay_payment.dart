/// Typed models for the Razorpay purchase (test or live, by the key the
/// backend returns):
///
///   backend order ([RazorpayOrder], `POST /create-order`)
///     -> Razorpay Standard Checkout ([RazorpayCheckoutRequest] in,
///        [RazorpayCheckoutResult] out)
///     -> `POST /verify-payment` (the three checkout values)
///     -> `GET /subscriptions/current` (see payment_backend_contract.dart)
///
/// The create-order body is VERIFIED. A body that does not match it is a
/// [FormatException], never a guessed value.
library;

import 'payment_provider.dart';

/// Razorpay key IDs: `rzp_test_…` (test mode) or `rzp_live_…` (live). The
/// key always comes from the backend (create-order `data.key`); which
/// prefixes a build accepts is decided by `allowedRazorpayKeyPrefixes`.
const String razorpayTestKeyPrefix = 'rzp_test_';
const String razorpayLiveKeyPrefix = 'rzp_live_';

/// Razorpay order IDs always start with `order_`.
const String razorpayOrderIdPrefix = 'order_';

/// The only currency the plans are sold in.
const String razorpayCurrencyInr = 'INR';

/// A Razorpay order the BACKEND created (server-side Orders API, priced
/// from its own plan table). The app never creates orders and never sends
/// an amount.
class RazorpayOrder {
  const RazorpayOrder({
    required this.orderId,
    required this.keyId,
    required this.amountPaise,
    required this.currency,
    this.paymentOrderId,
    this.subscriptionId,
    this.planName,
    this.customerName,
    this.customerMobile,
  });

  /// `data` of `POST /create-order` (verified):
  /// `{payment_order_id, order_id, razorpay_payment_id: null,
  ///   status: "pending", amount (paise), currency, subscription_id,
  ///   paid_at: null, key, plan_name, customer_name, customer_mobile}`.
  factory RazorpayOrder.fromData(Map<String, dynamic> data) {
    final orderId = data['order_id'];
    final keyId = data['key'];
    final amount = data['amount'];
    final currency = data['currency'];
    if (orderId is! String || orderId.isEmpty) {
      throw const FormatException('Order response has no order_id.');
    }
    if (keyId is! String || keyId.isEmpty) {
      throw const FormatException('Order response has no key.');
    }
    if (amount is! num || amount != amount.roundToDouble()) {
      throw const FormatException('Order amount must be whole paise.');
    }
    if (currency is! String || currency.isEmpty) {
      throw const FormatException('Order response has no currency.');
    }
    return RazorpayOrder(
      orderId: orderId,
      keyId: keyId,
      amountPaise: amount.toInt(),
      currency: currency,
      paymentOrderId: _int(data['payment_order_id']),
      subscriptionId: _int(data['subscription_id']),
      planName: _text(data['plan_name']),
      customerName: _text(data['customer_name']),
      customerMobile: _text(data['customer_mobile']),
    );
  }

  final String orderId;

  /// Public key ID (`data.key`) used only to open checkout. The key SECRET
  /// never leaves the backend.
  final String keyId;

  /// Smallest currency unit, passed to Razorpay unchanged.
  final int amountPaise;
  final String currency;

  /// The backend's own order and subscription row IDs (kept in memory for
  /// support/debugging; never logged).
  final int? paymentOrderId;
  final int? subscriptionId;
  final String? planName;

  /// Checkout prefill only. Kept in memory — never stored or logged.
  final String? customerName;
  final String? customerMobile;

  /// A Razorpay TEST key: no real money moves. Drives the test-mode texts
  /// outside production (production never accepts a test key).
  bool get isTestKey => keyId.startsWith(razorpayTestKeyPrefix);
}

/// Checks a backend order before checkout is opened. Null = OK; otherwise
/// the message to show — the checkout is not opened.
///
/// [allowedKeyPrefixes] are the key prefixes this build accepts (see
/// `allowedRazorpayKeyPrefixes`). The default is the strictest: test keys
/// only. A key with any other prefix is refused outright.
///
/// [expectedAmountPaise] is the price the user was shown (from
/// `GET /plans`). The backend's amount is authoritative, so a mismatch is
/// never "corrected" on the client: the purchase stops so nobody is charged
/// a price they were not shown.
String? validateRazorpayOrder(
  RazorpayOrder order, {
  required int expectedAmountPaise,
  List<String> allowedKeyPrefixes = const [razorpayTestKeyPrefix],
}) {
  if (!allowedKeyPrefixes.any(order.keyId.startsWith)) {
    // Not a key this build may use (a test key in production, a live key
    // in a development build, or an unknown prefix anywhere): no checkout
    // opens and the user gets the fixed "temporarily unavailable" text.
    return paymentsUnavailableMessage;
  }
  if (!order.orderId.startsWith(razorpayOrderIdPrefix)) {
    return 'Payment could not be started. Please try again.';
  }
  if (order.currency != razorpayCurrencyInr) {
    return 'Payment could not be started: unsupported currency.';
  }
  if (order.amountPaise <= 0) {
    return 'Payment could not be started. Please try again.';
  }
  if (order.amountPaise != expectedAmountPaise) {
    return 'The price for this plan has changed. No payment was taken — '
        'please go back and review the plan.';
  }
  return null;
}

/// What Razorpay Standard Checkout is opened with.
class RazorpayCheckoutRequest {
  const RazorpayCheckoutRequest({
    required this.order,
    required this.planName,
    this.prefillName,
    this.prefillContact,
  });

  final RazorpayOrder order;
  final String planName;

  /// `customer_name` / `customer_mobile` from create-order; left out when
  /// unknown. No email is sent.
  final String? prefillName;
  final String? prefillContact;

  /// EYYE24 brand colour (`AppColors.primary`, 0xFFDE2F4A).
  static const String themeColor = '#DE2F4A';

  /// The options map for `Razorpay.open`. No payment-method restriction:
  /// Razorpay Checkout shows every method enabled on the account.
  Map<String, dynamic> toOptions() {
    final prefill = <String, String>{
      'name': ?_text(prefillName),
      'contact': ?_text(prefillContact),
    };
    return {
      'key': order.keyId,
      'order_id': order.orderId,
      'amount': order.amountPaise,
      'currency': order.currency,
      'name': 'EYYE24',
      'description': planName,
      if (prefill.isNotEmpty) 'prefill': prefill,
      'theme': {'color': themeColor},
      // Back on Android / ✕ asks before closing, so a stray tap does not
      // drop a payment that is in progress.
      'modal': {'confirm_close': true},
    };
  }
}

/// How Razorpay Checkout ended, as reported on the device. A success here
/// is NOT proof of payment — only the backend is.
sealed class RazorpayCheckoutResult {
  const RazorpayCheckoutResult();
}

final class RazorpayCheckoutSuccess extends RazorpayCheckoutResult {
  const RazorpayCheckoutSuccess({
    required this.paymentId,
    required this.orderId,
    required this.signature,
  });

  final String paymentId;
  final String orderId;
  final String signature;

  /// Body of `POST /verify-payment` — exactly the three checkout values.
  Map<String, String> toVerifyJson() => {
    'razorpay_order_id': orderId,
    'razorpay_payment_id': paymentId,
    'razorpay_signature': signature,
  };
}

final class RazorpayCheckoutFailure extends RazorpayCheckoutResult {
  const RazorpayCheckoutFailure({this.code, this.description});

  /// Razorpay's error code (`Razorpay.NETWORK_ERROR`, ...), if any.
  final int? code;

  /// Razorpay's human-readable reason, if it sent one.
  final String? description;
}

/// The user closed checkout without paying.
final class RazorpayCheckoutCancelled extends RazorpayCheckoutResult {
  const RazorpayCheckoutCancelled();
}

/// The user picked an external wallet. The payment is NOT completed inside
/// Razorpay Checkout in that case, so it is treated as not paid.
final class RazorpayCheckoutExternalWallet extends RazorpayCheckoutResult {
  const RazorpayCheckoutExternalWallet(this.walletName);
  final String? walletName;
}

String? _text(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

int? _int(Object? value) => switch (value) {
  int i => i,
  String s => int.tryParse(s.trim()),
  _ => null,
};
