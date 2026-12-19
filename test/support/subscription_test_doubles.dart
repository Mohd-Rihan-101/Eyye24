import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:eyye24_app/features/subscription/data/local_subscription_repository.dart';
import 'package:eyye24_app/features/subscription/domain/plan_checkout.dart';
import 'package:eyye24_app/features/subscription/domain/plan_option.dart';
import 'package:eyye24_app/features/subscription/domain/user_subscription.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/plan_access_provider.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/subscription_plans_provider.dart';

import 'demo_test_doubles.dart';

/// `data` of `GET /plans` in the verified shape (strings for price and
/// status; features in `items[].description`). Plan 3 is inactive
/// (`status: "0"`) and must never be offered.
List<Map<String, dynamic>> plansJson() => [
  {
    'id': 1,
    'name': 'Trial',
    'type': 'monthly',
    'total_users': 1,
    'price': '1.00',
    'duration_days': 15,
    'short_description':
        'Single users and small families looking for essential family '
        'safety features.',
    'status': '1',
    'items': [
      for (final (i, d) in _trialFeatures.indexed)
        {'id': i + 1, 'plan_id': 1, 'description': d},
    ],
  },
  {
    'id': 2,
    'name': 'Family Plan – 2+ Members',
    'type': 'monthly',
    'total_users': 2,
    'price': '199.00',
    'duration_days': 30,
    'short_description':
        'Families who want centralized safety monitoring and emergency '
        'communication for multiple members.',
    'status': '1',
    'items': [
      for (final (i, d) in _familyFeatures.indexed)
        {'id': i + 10, 'plan_id': 2, 'description': d},
    ],
  },
  {
    'id': 3,
    'name': 'Retired Plan',
    'total_users': 5,
    'price': '999.00',
    'duration_days': 365,
    'short_description': 'Not offered.',
    'status': '0',
    'items': <Map<String, dynamic>>[],
  },
];

const _trialFeatures = [
  'Real-Time Location Tracking',
  'SOS Emergency Alerts',
  'Lost Phone Tracking',
  'Safety Reminders',
  'WhatsApp & Calling Access',
  'Secure Account Protection',
];

const _familyFeatures = [
  '2 Members',
  'Family Group Management',
  'Live Tracking Access',
  'Emergency SOS Alerts',
  'Special Emergency Ring',
  'Device Protection Features',
  'Priority Family Notifications',
];

/// The two active plans parsed from [plansJson] (Trial ₹1 / 15 days /
/// 1 user; Family ₹199 / 30 days / 2 users).
final List<PlanOption> apiPlans = parsePlans(plansJson());
final PlanOption apiTrialPlan = apiPlans[0];
final PlanOption apiFamilyPlan = apiPlans[1];

/// Choose Plan gets [plans] without any HTTP.
Override plansOverride([List<PlanOption>? plans]) =>
    subscriptionPlansProvider.overrideWith((ref) async => plans ?? apiPlans);

const testTrialPlan = CheckoutPlan(
  planId: 1,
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
  plansOverride(),
];

/// "The signed-in account is a Safe Circle admin" (owner or `admin` in a
/// circle), so the plan purchase UI and actions are open to it. For tests
/// of the plan and payment flow itself, which are admin-only.
Override get planAdminOverride =>
    planAccessProvider.overrideWithValue(PlanAccess.admin);
