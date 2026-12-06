/// THE ONE PLACE where backend payment shapes that are NOT yet confirmed
/// are read. Every assumption is a named constant below, so when the
/// backend developer confirms the real values only this file changes.
///
/// Confirmed (2026-12-01):
///  * `GET /payments/{order_id}/status` -> `data.status == "pending"` for an
///    unpaid order; `data.order_id`, `data.razorpay_payment_id` (null),
///    `data.paid_at` (null).
///  * `GET /subscriptions/current` -> `{is_active: false, subscription:
///    null}` when nothing is active.
///  * `POST /verify-payment` 422 -> Laravel `{message, errors}`.
///  * `POST /create-order` 409 -> "An active subscription already exists."
///    (2026-12-05).
///  * the active `subscription` object field names ([SubscriptionKeys],
///    first key of each list; 2026-12-05).
///
/// NOT confirmed (assumptions, see docs/RAZORPAY_AUDIT.md and the
/// "Questions for the backend developer"):
///  * status values after payment ([assumedPaidStatuses],
///    [assumedClosedStatuses], [assumedUnpaidStatuses]);
///  * how the fallback keys in [SubscriptionKeys] behave (not expected);
///  * the verify-payment success body (it is not read at all: any 2xx
///    means "submitted", and only `GET /subscriptions/current` decides).
library;

import 'plan_option.dart';
import 'user_subscription.dart';

// ---------------------------------------------------------------------------
// GET /payments/{order_id}/status
// ---------------------------------------------------------------------------

/// What the app may do with an order, from its server status.
enum PaymentOrderState {
  /// Not paid yet: checkout may be reopened for this same order.
  unpaid,

  /// The backend says it was paid. Never pay again; wait for
  /// `is_active`.
  paid,

  /// Failed / expired / cancelled on the backend: stop tracking it.
  closed,

  /// A value this app version doesn't know. Never reused, never treated as
  /// paid or as final.
  unknown,
}

/// CONFIRMED: "pending". ASSUMED: "created", "attempted" (Razorpay's own
/// order states for an unpaid order).
const Set<String> assumedUnpaidStatuses = {'pending', 'created', 'attempted'};

/// ASSUMED — not yet confirmed by the backend.
const Set<String> assumedPaidStatuses = {
  'paid',
  'captured',
  'success',
  'successful',
  'completed',
};

/// ASSUMED — not yet confirmed by the backend.
const Set<String> assumedClosedStatuses = {
  'failed',
  'expired',
  'cancelled',
  'canceled',
};

PaymentOrderState classifyPaymentStatus(Object? status) {
  if (status is! String) return PaymentOrderState.unknown;
  final value = status.trim().toLowerCase();
  if (assumedUnpaidStatuses.contains(value)) return PaymentOrderState.unpaid;
  if (assumedPaidStatuses.contains(value)) return PaymentOrderState.paid;
  if (assumedClosedStatuses.contains(value)) return PaymentOrderState.closed;
  return PaymentOrderState.unknown;
}

/// `data` of `GET /payments/{order_id}/status`.
class PaymentOrderStatus {
  const PaymentOrderStatus({
    required this.orderId,
    required this.rawStatus,
    required this.state,
    this.paidAt,
  });

  /// Throws [FormatException] when `order_id` is missing. An unreadable
  /// `status` is [PaymentOrderState.unknown], not an error.
  factory PaymentOrderStatus.fromData(Map<String, dynamic> data) {
    final orderId = data['order_id'];
    if (orderId is! String || orderId.isEmpty) {
      throw const FormatException('Payment status has no order_id.');
    }
    final status = data['status'];
    final paidAt = data['paid_at'];
    return PaymentOrderStatus(
      orderId: orderId,
      rawStatus: status is String ? status : null,
      state: classifyPaymentStatus(status),
      paidAt: paidAt is String ? DateTime.tryParse(paidAt)?.toUtc() : null,
    );
  }

  final String orderId;
  final String? rawStatus;
  final PaymentOrderState state;

  /// `paid_at` when the backend sets it (shape assumed: ISO-8601 string).
  final DateTime? paidAt;
}

// ---------------------------------------------------------------------------
// GET /subscriptions/current
// ---------------------------------------------------------------------------

/// Keys of the active `subscription` object, tried in order. The FIRST key
/// of each list is the CONFIRMED field (2026-12-05: `{id, user_id,
/// plan_id, plan_name, price (string, rupees), duration_days, start_date,
/// expire_date (ISO UTC), status, auto_renew, cancelled_at, renewed_at,
/// remarks, transaction_id}`); the rest are tolerated fallbacks. None is
/// required: a missing or unreadable one is simply not shown.
abstract final class SubscriptionKeys {
  static const planId = ['plan_id'];
  static const planName = ['plan_name', 'name'];
  static const price = ['price'];
  static const durationDays = ['duration_days'];
  static const totalUsers = ['total_users', 'max_members'];
  static const transactionId = ['transaction_id', 'razorpay_payment_id'];
  static const startsAt = ['start_date', 'starts_at', 'started_at'];
  static const endsAt = [
    'expire_date',
    'ends_at',
    'end_date',
    'expires_at',
    'expiry_date',
  ];

  /// A nested plan object, if the backend embeds one (`subscription.plan`).
  static const nestedPlan = 'plan';
}

/// `data` of `GET /subscriptions/current` for the signed-in [userId].
///
/// * `is_active` must be a bool (`true`/`false`; `1`/`0` and "1"/"0" are
///   accepted). Missing or unreadable -> [FormatException]: the caller
///   then treats the plan as not active, but reports an error.
/// * `is_active: false` -> null, whatever `subscription` holds (a pending
///   subscription created by create-order is never shown as a plan).
/// * `is_active: true` -> a server [UserSubscription] whose
///   [UserSubscription.serverIsActive] is true. Its details are read
///   best-effort from `subscription` (may be null or any shape).
UserSubscription? parseCurrentSubscription(
  Object? data, {
  required int userId,
}) {
  if (data is! Map) {
    throw const FormatException('Current subscription must be an object.');
  }
  final isActive = _bool(data['is_active']);
  if (isActive == null) {
    throw const FormatException('Current subscription has no "is_active".');
  }
  if (!isActive) return null;

  final raw = data['subscription'];
  final details = raw is Map ? raw.cast<String, dynamic>() : const {};
  final nested = details[SubscriptionKeys.nestedPlan];
  final plan = nested is Map ? nested.cast<String, dynamic>() : const {};

  /// The first non-null [keys] value in `subscription`, then the first
  /// [planKeys] value in a nested `subscription.plan`.
  Object? pick(List<String> keys, [List<String> planKeys = const []]) {
    for (final key in keys) {
      if (details[key] != null) return details[key];
    }
    for (final key in planKeys) {
      if (plan[key] != null) return plan[key];
    }
    return null;
  }

  return UserSubscription(
    userId: userId,
    planId: _idText(pick(SubscriptionKeys.planId, const ['id'])),
    planName: _text(pick(SubscriptionKeys.planName, const ['name'])),
    // `price` is a rupee string ("1.00"), converted to integer paise. A
    // field named `amount` is never read: its unit is unknown.
    amountPaise: parseRupeesToPaise(pick(SubscriptionKeys.price)),
    durationDays: _int(
      pick(SubscriptionKeys.durationDays, SubscriptionKeys.durationDays),
    ),
    totalUsers: _int(
      pick(SubscriptionKeys.totalUsers, SubscriptionKeys.totalUsers),
    ),
    transactionId: _text(pick(SubscriptionKeys.transactionId)),
    startedAt: _date(pick(SubscriptionKeys.startsAt)),
    expiresAt: _date(pick(SubscriptionKeys.endsAt)),
    paymentStatus: SubscriptionPaymentStatus.success,
    status: SubscriptionStatus.active,
    source: razorpayPaymentSource,
    serverIsActive: true,
  );
}

// ---------------------------------------------------------------------------
// POST /verify-payment
// ---------------------------------------------------------------------------

/// The success body is NOT known, so it is not parsed. The only thing read
/// from a 2xx body is an explicit `success: false`, which is treated as the
/// backend refusing the payment. Returns true when the 2xx answer counts as
/// "submitted".
bool isVerifySubmitted(Object? body) =>
    !(body is Map && body['success'] == false);

// ---------------------------------------------------------------------------

bool? _bool(Object? value) => switch (value) {
  bool b => b,
  1 || '1' || 'true' => true,
  0 || '0' || 'false' => false,
  _ => null,
};

String? _text(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

String? _idText(Object? value) => switch (value) {
  int i => '$i',
  String s when s.trim().isNotEmpty => s.trim(),
  _ => null,
};

int? _int(Object? value) => switch (value) {
  int i => i,
  double d when d.isFinite && d == d.roundToDouble() => d.toInt(),
  String s => int.tryParse(s.trim()),
  _ => null,
};

/// Backend dates are UTC (confirmed for `expire_date`). A string with an
/// offset/`Z` is converted to UTC; one WITHOUT a zone (e.g. Laravel's
/// "2026-12-20 10:00:00") is taken as UTC too — never as phone-local time.
/// The UI converts to the phone's local time for display.
DateTime? _date(Object? value) {
  if (value is! String) return null;
  final parsed = DateTime.tryParse(value.trim());
  if (parsed == null) return null;
  if (parsed.isUtc) return parsed;
  final hasZone = RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(value.trim());
  if (hasZone) return parsed.toUtc();
  return DateTime.utc(
    parsed.year,
    parsed.month,
    parsed.day,
    parsed.hour,
    parsed.minute,
    parsed.second,
    parsed.millisecond,
    parsed.microsecond,
  );
}
