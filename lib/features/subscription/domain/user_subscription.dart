import 'plan_checkout.dart';

/// `source` of a subscription bought through the local demo payment —
/// simulated on this device, never charged, never server-verified.
const String localDemoPaymentSource = 'local_demo';

/// `source` of a subscription the backend reports through
/// `GET /subscriptions/current` (paid through Razorpay, test or live). Never
/// created or saved on the device.
const String razorpayPaymentSource = 'razorpay';

enum SubscriptionPaymentStatus { success, failed }

/// The status stored with the record. Expiry is NOT written back to storage:
/// [UserSubscription.statusAt] derives `expired` from [UserSubscription
/// .expiresAt], so the saved dates are never rewritten on app open.
enum SubscriptionStatus { active, expired, cancelled }

/// One account's subscription.
///
/// Two kinds:
///  * LOCAL DEMO ([localDemoPaymentSource]): created on this device and
///    saved by `LocalSubscriptionRepository`. Every field is set and
///    "active" is derived from [expiresAt].
///  * SERVER ([razorpayPaymentSource]): from `GET /subscriptions/
///    current`. [serverIsActive] is the backend's `is_active` and is the
///    ONLY thing that decides whether it is active. The shape of the
///    backend's subscription object is not known yet, so every detail
///    (plan name, dates, member limit, transaction ID) is optional and is
///    shown only when the backend actually sent it.
class UserSubscription {
  const UserSubscription({
    required this.userId,
    required this.planId,
    required this.planName,
    required this.amountPaise,
    required this.durationDays,
    required this.totalUsers,
    required this.transactionId,
    required this.startedAt,
    required this.expiresAt,
    required this.paymentStatus,
    required this.status,
    required this.source,
    this.serverIsActive,
  });

  /// A demo subscription that starts when the payment was confirmed:
  /// `expiresAt = confirmedAt + durationDays`, both in UTC.
  factory UserSubscription.activate({
    required int userId,
    required CheckoutPlan plan,
    required String transactionId,
    required DateTime confirmedAt,
    required String source,
  }) {
    final startedAt = confirmedAt.toUtc();
    return UserSubscription(
      userId: userId,
      planId: '${plan.planId}',
      planName: plan.name,
      amountPaise: plan.amountPaise,
      durationDays: plan.durationDays,
      totalUsers: plan.totalUsers,
      transactionId: transactionId,
      startedAt: startedAt,
      expiresAt: startedAt.add(Duration(days: plan.durationDays)),
      paymentStatus: SubscriptionPaymentStatus.success,
      status: SubscriptionStatus.active,
      source: source,
    );
  }

  /// A record saved on this device (local demo). Throws [FormatException]
  /// for a malformed or incomplete record.
  factory UserSubscription.fromJson(Map<String, dynamic> json) {
    T field<T>(String key) {
      final value = json[key];
      if (value is! T) throw FormatException('Invalid subscription "$key".');
      return value;
    }

    E named<E extends Enum>(List<E> values, String key) {
      final name = field<String>(key);
      for (final value in values) {
        if (value.name == name) return value;
      }
      throw FormatException('Unknown subscription "$key": $name.');
    }

    return UserSubscription(
      userId: field<num>('user_id').toInt(),
      planId: field<String>('plan_id'),
      planName: field<String>('plan_name'),
      amountPaise: field<num>('amount_paise').toInt(),
      durationDays: field<num>('duration_days').toInt(),
      totalUsers: field<num>('total_users').toInt(),
      transactionId: field<String>('transaction_id'),
      startedAt: DateTime.parse(field<String>('started_at')).toUtc(),
      expiresAt: DateTime.parse(field<String>('expires_at')).toUtc(),
      paymentStatus: named(SubscriptionPaymentStatus.values, 'payment_status'),
      status: named(SubscriptionStatus.values, 'status'),
      source: field<String>('source'),
    );
  }

  /// The authenticated account's server ID ([AuthUser.id]).
  final int userId;
  final String? planId;
  final String? planName;
  final int? amountPaise;
  final int? durationDays;
  final int? totalUsers;

  /// `DEMO-…` for the local demo payment; the backend's payment ID when it
  /// reports one.
  final String? transactionId;

  /// UTC.
  final DateTime? startedAt;

  /// UTC. A demo subscription is expired from this instant on.
  final DateTime? expiresAt;
  final SubscriptionPaymentStatus paymentStatus;

  /// As saved; use [statusAt] for the current status.
  final SubscriptionStatus status;

  /// [localDemoPaymentSource] or [razorpayPaymentSource].
  final String source;

  /// The backend's `is_active` (server records only; null for the demo).
  final bool? serverIsActive;

  bool get isLocalDemo => source == localDemoPaymentSource;

  bool get isRazorpay => source == razorpayPaymentSource;

  /// [status], except that an active record past [expiresAt] is `expired`.
  /// A server record follows [serverIsActive] only.
  SubscriptionStatus statusAt(DateTime now) {
    final server = serverIsActive;
    if (server != null) {
      return server ? SubscriptionStatus.active : SubscriptionStatus.expired;
    }
    final expiry = expiresAt;
    return status == SubscriptionStatus.active &&
            (expiry == null || !now.toUtc().isBefore(expiry))
        ? SubscriptionStatus.expired
        : status;
  }

  /// Active only if it belongs to [userId] and:
  ///  * server record: the backend said `is_active: true`;
  ///  * demo record: the payment succeeded and [now] is before [expiresAt].
  bool isActiveFor(int userId, DateTime now) {
    if (this.userId != userId) return false;
    final server = serverIsActive;
    if (server != null) return server;
    return paymentStatus == SubscriptionPaymentStatus.success &&
        statusAt(now) == SubscriptionStatus.active;
  }

  /// A copy whose missing details are filled from [plan] — used right after
  /// a purchase, when the app knows which plan was just paid for but the
  /// backend's subscription object did not say. [transactionId] (the
  /// Razorpay payment ID from checkout, in memory only) is used only when
  /// the backend reported none.
  UserSubscription withPlanDetails(
    CheckoutPlan plan, {
    String? transactionId,
  }) => UserSubscription(
    userId: userId,
    planId: planId ?? '${plan.planId}',
    planName: planName ?? plan.name,
    amountPaise: amountPaise ?? plan.amountPaise,
    durationDays: durationDays ?? plan.durationDays,
    totalUsers: totalUsers ?? plan.totalUsers,
    transactionId: this.transactionId ?? transactionId,
    startedAt: startedAt,
    expiresAt: expiresAt,
    paymentStatus: paymentStatus,
    status: status,
    source: source,
    serverIsActive: serverIsActive,
  );

  /// Only demo records are saved; every field is set for them.
  Map<String, dynamic> toJson() => {
    'user_id': userId,
    'plan_id': planId,
    'plan_name': planName,
    'amount_paise': amountPaise,
    'duration_days': durationDays,
    'total_users': totalUsers,
    'transaction_id': transactionId,
    'started_at': startedAt?.toUtc().toIso8601String(),
    'expires_at': expiresAt?.toUtc().toIso8601String(),
    'payment_status': paymentStatus.name,
    'status': status.name,
    'source': source,
  };
}
