import 'plan_checkout.dart';

/// `source` of a subscription bought through the local demo payment —
/// simulated on this device, never charged, never server-verified.
const String localDemoPaymentSource = 'local_demo';

enum SubscriptionPaymentStatus { success, failed }

/// The status stored with the record. Expiry is NOT written back to storage:
/// [UserSubscription.statusAt] derives `expired` from [UserSubscription
/// .expiresAt], so the saved dates are never rewritten on app open.
enum SubscriptionStatus { active, expired, cancelled }

/// One account's subscription.
///
/// Today it is created only by the local demo payment and saved on this
/// device (see `LocalSubscriptionRepository`), so it is NOT a secure,
/// server-verified entitlement and does not sync between devices. The same
/// model is meant to hold a Razorpay/backend subscription later.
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
  });

  /// A subscription that starts when the payment was confirmed:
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
      planId: plan.id,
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

  /// Throws [FormatException] for a malformed or incomplete record.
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
  final String planId;
  final String planName;
  final int amountPaise;
  final int durationDays;
  final int totalUsers;

  /// `DEMO-…` for the local demo payment.
  final String transactionId;

  /// UTC.
  final DateTime startedAt;

  /// UTC. The subscription is expired from this instant on.
  final DateTime expiresAt;
  final SubscriptionPaymentStatus paymentStatus;

  /// As saved; use [statusAt] for the current status.
  final SubscriptionStatus status;

  /// [localDemoPaymentSource] for now.
  final String source;

  bool get isLocalDemo => source == localDemoPaymentSource;

  /// Whole rupees (all plan prices are whole).
  int get amountRupees => amountPaise ~/ 100;

  /// [status], except that an active record past [expiresAt] is `expired`.
  SubscriptionStatus statusAt(DateTime now) =>
      status == SubscriptionStatus.active && !now.toUtc().isBefore(expiresAt)
      ? SubscriptionStatus.expired
      : status;

  /// Active only if it belongs to [userId], the payment succeeded, and
  /// [now] is before [expiresAt] (`now >= expiresAt` is expired).
  bool isActiveFor(int userId, DateTime now) =>
      this.userId == userId &&
      paymentStatus == SubscriptionPaymentStatus.success &&
      statusAt(now) == SubscriptionStatus.active;

  Map<String, dynamic> toJson() => {
    'user_id': userId,
    'plan_id': planId,
    'plan_name': planName,
    'amount_paise': amountPaise,
    'duration_days': durationDays,
    'total_users': totalUsers,
    'transaction_id': transactionId,
    'started_at': startedAt.toUtc().toIso8601String(),
    'expires_at': expiresAt.toUtc().toIso8601String(),
    'payment_status': paymentStatus.name,
    'status': status.name,
    'source': source,
  };
}
