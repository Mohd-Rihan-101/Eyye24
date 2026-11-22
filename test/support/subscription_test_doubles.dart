import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:eyye24_app/features/subscription/data/local_subscription_repository.dart';
import 'package:eyye24_app/features/subscription/domain/plan_checkout.dart';
import 'package:eyye24_app/features/subscription/domain/user_subscription.dart';

import 'demo_test_doubles.dart';

const testTrialPlan = CheckoutPlan(
  id: 'trial',
  name: 'Trial',
  amountPaise: 100,
  durationDays: 15,
  totalUsers: 1,
);

/// A saved local-demo subscription for [userId].
UserSubscription testSubscription({
  required int userId,
  required DateTime confirmedAt,
  CheckoutPlan plan = testTrialPlan,
}) => UserSubscription.activate(
  userId: userId,
  plan: plan,
  transactionId: 'DEMO-TEST',
  confirmedAt: confirmedAt,
  source: localDemoPaymentSource,
);

/// Every account that asks has an active subscription (until year 2100).
///
/// For tests about other features that expect Splash/OTP/Profile Setup to
/// land on Home: an account without an active plan is first shown the
/// optional plan prompt (Choose Plan) instead.
class AlwaysSubscribedRepository extends LocalSubscriptionRepository {
  AlwaysSubscribedRepository() : super(FakeLocalStore());

  @override
  Future<UserSubscription?> read(int userId) async =>
      testSubscription(userId: userId, confirmedAt: DateTime.utc(2100));
}

/// Overrides for "the signed-in account has an active subscription".
List<Override> get activeSubscriptionOverrides => [
  localSubscriptionRepositoryProvider.overrideWithValue(
    AlwaysSubscribedRepository(),
  ),
];
