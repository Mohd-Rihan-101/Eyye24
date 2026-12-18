import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/subscription/data/local_demo_payment_gateway.dart';
import 'package:eyye24_app/features/subscription/data/local_subscription_repository.dart';
import 'package:eyye24_app/features/subscription/data/payment_providers.dart';
import 'package:eyye24_app/features/subscription/data/razorpay_test_payment_gateway.dart';
import 'package:eyye24_app/features/subscription/domain/payment.dart';
import 'package:eyye24_app/features/subscription/domain/payment_provider.dart';
import 'package:eyye24_app/features/subscription/domain/plan_checkout.dart';

import 'package:eyye24_app/features/subscription/domain/user_subscription.dart';
import 'package:eyye24_app/features/subscription/domain/payment_backend_contract.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/plan_purchase_controller.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/subscription_status_provider.dart';

import '../../support/demo_test_doubles.dart';
import '../../support/subscription_test_doubles.dart';
import '../auth/test_doubles.dart';
import 'razorpay_test_payment_test.dart' show FakeRemote;

final _now = DateTime.utc(2026, 11, 28, 10);
final _userId = testAuthUserComplete.id;

/// A Razorpay-sourced gateway that returns [result].
class _ScriptedRazorpayGateway implements PlanPaymentGateway {
  _ScriptedRazorpayGateway(this.result);
  PaymentResult result;
  int calls = 0;

  @override
  String get source => razorpayPaymentSource;

  @override
  bool get isDemo => false;

  @override
  Future<PaymentResult> pay(CheckoutPlan plan, {required int userId}) async {
    calls++;
    return result;
  }
}

/// `GET /subscriptions/current` with `is_active: true`.
UserSubscription _active() => parseCurrentSubscription({
  'is_active': true,
  'subscription': {
    'plan_id': 1,
    'plan_name': 'Trial',
    'transaction_id': 'pay_SERVER1',
    'starts_at': '2026-11-28T10:00:00Z',
    'ends_at': '2026-12-13T10:00:00Z',
  },
}, userId: _userId)!;

late FakeLocalStore store;
late FakeRemote remote;

ProviderContainer _container({PlanPaymentGateway? gateway}) {
  store = FakeLocalStore();
  remote = FakeRemote();
  final container = ProviderContainer(
    overrides: [
      localStoreProvider.overrideWithValue(store),
      subscriptionClockProvider.overrideWithValue(() => _now),
      paymentProviderProvider.overrideWithValue(PaymentProvider.razorpay),
      subscriptionPaymentRemoteDataSourceProvider.overrideWithValue(remote),
      if (gateway != null)
        planPaymentGatewayProvider.overrideWithValue(gateway),
      // Buying is admin-only; this account is a Safe Circle admin.
      planAdminOverride,
    ],
  );
  addTearDown(container.dispose);
  container
      .read(authSessionProvider.notifier)
      .setAuthenticated(user: testAuthUserComplete, isProfileComplete: true);
  return container;
}

void main() {
  test('Razorpay build wires the Razorpay gateway, never the demo', () {
    final c = _container();
    final gateway = c.read(planPaymentGatewayProvider);
    expect(gateway, isA<RazorpayTestPaymentGateway>());
    expect(gateway, isNot(isA<LocalDemoPaymentGateway>()));
    expect(gateway.isDemo, isFalse);
  });

  test('unavailable build refuses purchases visibly', () async {
    final c = ProviderContainer(
      overrides: [
        paymentProviderProvider.overrideWithValue(PaymentProvider.unavailable),
      ],
    );
    addTearDown(c.dispose);
    final gateway = c.read(planPaymentGatewayProvider);
    expect(gateway, isA<UnavailablePaymentGateway>());
    expect(
      await gateway.pay(apiTrialPlan.checkoutPlan, userId: 1),
      isA<PaymentFailed>(),
    );
  });

  test(
    'backend-confirmed subscription is published, not saved locally',
    () async {
      final c = _container(
        gateway: _ScriptedRazorpayGateway(
          PaymentConfirmed(
            transactionId: 'pay_SERVER1',
            subscription: _active(),
          ),
        ),
      );
      final outcome = await c
          .read(planPurchaseProvider.notifier)
          .purchase(apiTrialPlan);

      expect(outcome, PlanPurchaseOutcome.activated);
      final sub = c.read(subscriptionStatusProvider).value!;
      expect(sub.transactionId, 'pay_SERVER1');
      expect(sub.isRazorpay, isTrue);
      // Nothing device-made: the local subscription store stays empty.
      expect(
        store.values.keys.where((k) => !k.contains('pending_razorpay')),
        isEmpty,
      );
    },
  );

  test(
    'Razorpay confirmation WITHOUT backend subscription -> failed',
    () async {
      final c = _container(
        gateway: _ScriptedRazorpayGateway(
          const PaymentConfirmed(transactionId: 'pay_x'),
        ),
      );
      final outcome = await c
          .read(planPurchaseProvider.notifier)
          .purchase(apiTrialPlan);
      expect(outcome, PlanPurchaseOutcome.failed);
      expect(c.read(subscriptionStatusProvider).value, isNull);
      expect(store.values, isEmpty);
    },
  );

  test('pending -> pending state, nothing activated', () async {
    final c = _container(
      gateway: _ScriptedRazorpayGateway(const PaymentPending('wait')),
    );
    final outcome = await c
        .read(planPurchaseProvider.notifier)
        .purchase(apiTrialPlan);
    expect(outcome, PlanPurchaseOutcome.pending);
    expect(c.read(planPurchaseProvider).isPending, isTrue);
    expect(c.read(subscriptionStatusProvider).value, isNull);
  });

  test(
    'failure -> error for Retry; cancel -> notice; neither activates',
    () async {
      final gateway = _ScriptedRazorpayGateway(const PaymentFailed('Declined'));
      final c = _container(gateway: gateway);
      final purchase = c.read(planPurchaseProvider.notifier);

      expect(await purchase.purchase(apiTrialPlan), PlanPurchaseOutcome.failed);
      expect(c.read(planPurchaseProvider).error, 'Declined');

      gateway.result = const PaymentCancelled();
      expect(
        await purchase.purchase(apiTrialPlan),
        PlanPurchaseOutcome.cancelled,
      );
      expect(c.read(planPurchaseProvider).notice, contains('cancelled'));
      expect(c.read(subscriptionStatusProvider).value, isNull);
    },
  );

  test('double tap: second purchase while processing is ignored', () async {
    final gateway = _ScriptedRazorpayGateway(const PaymentCancelled());
    final c = _container(gateway: gateway);
    final purchase = c.read(planPurchaseProvider.notifier);
    final first = purchase.purchase(apiTrialPlan);
    expect(await purchase.purchase(apiTrialPlan), PlanPurchaseOutcome.busy);
    await first;
    expect(gateway.calls, 1);
  });

  test('checkStatus: reconciles with the backend (app restarted)', () async {
    final c = _container(
      gateway: _ScriptedRazorpayGateway(const PaymentPending('wait')),
    );
    final purchase = c.read(planPurchaseProvider.notifier);
    await purchase.purchase(apiTrialPlan);

    // Backend not active yet.
    expect(await purchase.checkStatus(), PlanPurchaseOutcome.pending);

    // Webhook processed the captured payment.
    remote.current = _active();
    expect(await purchase.checkStatus(), PlanPurchaseOutcome.activated);
    expect(
      c.read(subscriptionStatusProvider).value?.transactionId,
      'pay_SERVER1',
    );
  });

  test('Razorpay build ignores a device-saved demo subscription', () async {
    final c = _container();
    await c
        .read(localSubscriptionRepositoryProvider)
        .save(
          UserSubscription.activate(
            userId: _userId,
            plan: apiTrialPlan.checkoutPlan,
            transactionId: 'DEMO-1',
            confirmedAt: _now,
            source: localDemoPaymentSource,
          ),
        );
    expect(await c.read(subscriptionStatusProvider.future), isNull);
  });
}
