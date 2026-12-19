import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/subscription/data/local_demo_payment_gateway.dart';
import 'package:eyye24_app/features/subscription/data/local_subscription_repository.dart';
import 'package:eyye24_app/features/subscription/domain/payment.dart';
import 'package:eyye24_app/features/subscription/domain/plan_checkout.dart';
import 'package:eyye24_app/features/subscription/domain/plan_option.dart';
import 'package:eyye24_app/features/subscription/domain/user_subscription.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/plan_purchase_controller.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/subscription_status_provider.dart';

import '../../support/demo_test_doubles.dart';
import '../../support/subscription_test_doubles.dart';
import '../auth/test_doubles.dart';

final _confirmedAt = DateTime.utc(2026, 11, 16, 10, 30);

/// Drops every write, like [SecureLocalStore] when storage is unavailable.
class _DroppingStore extends FakeLocalStore {
  @override
  Future<void> write(String key, String value) async {}
}

class _ScriptedGateway implements PlanPaymentGateway {
  _ScriptedGateway(this.result);

  final PaymentResult result;
  final List<(CheckoutPlan, int)> calls = [];

  @override
  String get source => 'scripted';

  @override
  bool get isDemo => false;

  @override
  Future<PaymentResult> pay(CheckoutPlan plan, {required int userId}) async {
    calls.add((plan, userId));
    return result;
  }
}

const _user = AuthUser(id: 7, mobile: '+919876543210', name: 'Asha');

void main() {
  group('expiry', () {
    test('Trial: expiresAt = confirmedAt + 15 days, in UTC', () {
      final s = UserSubscription.activate(
        userId: 7,
        plan: apiTrialPlan.checkoutPlan,
        transactionId: 'DEMO-1',
        confirmedAt: _confirmedAt,
        source: localDemoPaymentSource,
      );
      expect(s.startedAt, _confirmedAt);
      expect(s.expiresAt, DateTime.utc(2026, 12, 1, 10, 30));
      expect(s.expiresAt!.isUtc, isTrue);
      expect(s.amountPaise, 100);
      expect(s.durationDays, 15);
      expect(s.totalUsers, 1);
    });

    test('Family: expiresAt = confirmedAt + 30 days', () {
      final s = UserSubscription.activate(
        userId: 7,
        plan: apiFamilyPlan.checkoutPlan,
        transactionId: 'DEMO-1',
        confirmedAt: _confirmedAt,
        source: localDemoPaymentSource,
      );
      expect(s.expiresAt, DateTime.utc(2026, 12, 16, 10, 30));
      expect(s.amountPaise, 19900);
      expect(s.totalUsers, 2);
    });

    test('a local-time confirmation is stored as the same UTC instant', () {
      final local = DateTime(2026, 11, 16, 16);
      final s = testSubscription(userId: 7, confirmedAt: local);
      expect(s.startedAt!.isUtc, isTrue);
      expect(s.startedAt, local.toUtc());
    });

    test('active strictly before expiresAt; expired at and after it', () {
      final s = testSubscription(userId: 7, confirmedAt: _confirmedAt);
      final oneMs = const Duration(milliseconds: 1);
      expect(s.isActiveFor(7, _confirmedAt), isTrue);
      expect(s.isActiveFor(7, s.expiresAt!.subtract(oneMs)), isTrue);
      expect(s.isActiveFor(7, s.expiresAt!), isFalse);
      expect(s.statusAt(s.expiresAt!), SubscriptionStatus.expired);
      expect(
        s.isActiveFor(7, s.expiresAt!.add(const Duration(days: 9))),
        false,
      );
      // The stored status itself is never rewritten.
      expect(s.status, SubscriptionStatus.active);
    });

    test('never active for another account', () {
      final s = testSubscription(userId: 7, confirmedAt: _confirmedAt);
      expect(s.isActiveFor(8, _confirmedAt), isFalse);
    });

    test('never active without a successful payment', () {
      final json = testSubscription(
        userId: 7,
        confirmedAt: _confirmedAt,
      ).toJson()..['payment_status'] = 'failed';
      final s = UserSubscription.fromJson(json);
      expect(s.isActiveFor(7, _confirmedAt), isFalse);
    });

    test('JSON round trip keeps every field', () {
      final s = testSubscription(userId: 7, confirmedAt: _confirmedAt);
      final back = UserSubscription.fromJson(
        (jsonDecode(jsonEncode(s.toJson())) as Map).cast<String, dynamic>(),
      );
      expect(back.toJson(), s.toJson());
      expect(back.source, 'local_demo');
      expect(back.isLocalDemo, isTrue);
    });
  });

  group('LocalSubscriptionRepository', () {
    test('one record per account; accounts never see each other', () async {
      final store = FakeLocalStore();
      final repo = LocalSubscriptionRepository(store);
      expect(
        await repo.save(testSubscription(userId: 1, confirmedAt: _confirmedAt)),
        isTrue,
      );
      expect((await repo.read(1))?.userId, 1);
      expect(await repo.read(2), isNull);
      expect(store.values.keys, ['eyye24_subscription_1']);
    });

    test('a record whose user_id does not match its key is ignored', () async {
      final store = FakeLocalStore();
      store.values[LocalSubscriptionRepository.keyFor(2)] = jsonEncode(
        testSubscription(userId: 1, confirmedAt: _confirmedAt).toJson(),
      );
      expect(await LocalSubscriptionRepository(store).read(2), isNull);
    });

    test('unreadable records are ignored, never active', () async {
      final store = FakeLocalStore();
      final repo = LocalSubscriptionRepository(store);
      for (final raw in ['not json', '{}', '{"user_id": 1}', '[1,2]']) {
        store.values[LocalSubscriptionRepository.keyFor(1)] = raw;
        expect(await repo.read(1), isNull, reason: raw);
      }
    });

    test('a write the store dropped reports failure', () async {
      final repo = LocalSubscriptionRepository(_DroppingStore());
      expect(
        await repo.save(testSubscription(userId: 1, confirmedAt: _confirmedAt)),
        isFalse,
      );
    });
  });

  group('LocalDemoPaymentGateway', () {
    test(
      'is labelled demo, source local_demo, and returns a DEMO- id',
      () async {
        final gateway = LocalDemoPaymentGateway(
          () => _confirmedAt,
          random: Random(1),
        );
        expect(gateway.isDemo, isTrue);
        expect(gateway.source, 'local_demo');
        final result = await gateway.pay(apiTrialPlan.checkoutPlan, userId: 7);
        expect(
          (result as PaymentConfirmed).transactionId,
          matches(
            RegExp(
              '^DEMO-${_confirmedAt.millisecondsSinceEpoch}-[0-9A-F]{4}\$',
            ),
          ),
        );
      },
    );

    test('is the configured gateway (no real gateway is wired)', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(
        container.read(planPaymentGatewayProvider),
        isA<LocalDemoPaymentGateway>(),
      );
    });
  });

  group('PlanPurchaseController', () {
    late FakeLocalStore store;
    late ProviderContainer container;

    ProviderContainer make(
      PlanPaymentGateway gateway, {
      bool signedIn = true,
      FakeLocalStore? localStore,
    }) {
      store = localStore ?? FakeLocalStore();
      container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          subscriptionClockProvider.overrideWithValue(() => _confirmedAt),
          planPaymentGatewayProvider.overrideWithValue(gateway),
          authLocalStorageProvider.overrideWithValue(FakeAuthLocalStorage()),
          // Buying is admin-only; this account is a Safe Circle admin.
          planAdminOverride,
        ],
      );
      addTearDown(container.dispose);
      if (signedIn) {
        container
            .read(authSessionProvider.notifier)
            .setAuthenticated(user: _user, isProfileComplete: true);
      }
      return container;
    }

    Future<PlanPurchaseOutcome> buy(PlanOption option) =>
        container.read(planPurchaseProvider.notifier).purchase(option);

    test(
      'confirmed -> saved for the signed-in account and published',
      () async {
        final gateway = _ScriptedGateway(
          const PaymentConfirmed(transactionId: 'TX-1'),
        );
        make(gateway);
        expect(await buy(apiFamilyPlan), PlanPurchaseOutcome.activated);

        expect(gateway.calls.single.$2, _user.id);
        expect(gateway.calls.single.$1.amountPaise, 19900);
        final saved = await LocalSubscriptionRepository(store).read(_user.id);
        expect(saved!.transactionId, 'TX-1');
        expect(saved.source, 'scripted');
        expect(saved.expiresAt, _confirmedAt.add(const Duration(days: 30)));
        expect(
          container.read(subscriptionStatusProvider).value?.transactionId,
          'TX-1',
        );
        expect(container.read(planPurchaseProvider).isProcessing, isFalse);
      },
    );

    test('cancelled -> nothing saved, no error', () async {
      make(_ScriptedGateway(const PaymentCancelled()));
      expect(await buy(apiTrialPlan), PlanPurchaseOutcome.cancelled);
      expect(store.values, isEmpty);
      expect(container.read(planPurchaseProvider).error, isNull);
    });

    test('failed -> nothing saved, error shown', () async {
      make(_ScriptedGateway(const PaymentFailed('Declined.')));
      expect(await buy(apiTrialPlan), PlanPurchaseOutcome.failed);
      expect(store.values, isEmpty);
      expect(container.read(planPurchaseProvider).error, 'Declined.');
    });

    test(
      'a save that did not persist is a failure, not an activation',
      () async {
        make(
          _ScriptedGateway(const PaymentConfirmed(transactionId: 'TX-1')),
          localStore: _DroppingStore(),
        );
        expect(await buy(apiTrialPlan), PlanPurchaseOutcome.failed);
        expect(container.read(subscriptionStatusProvider).value, isNull);
      },
    );

    test('signed out -> failed, the gateway is never called', () async {
      final gateway = _ScriptedGateway(
        const PaymentConfirmed(transactionId: 'TX-1'),
      );
      make(gateway, signedIn: false);
      expect(await buy(apiTrialPlan), PlanPurchaseOutcome.failed);
      expect(gateway.calls, isEmpty);
    });

    test('an already-active account cannot buy again', () async {
      final gateway = _ScriptedGateway(
        const PaymentConfirmed(transactionId: 'TX-2'),
      );
      make(gateway);
      await LocalSubscriptionRepository(
        store,
      ).save(testSubscription(userId: _user.id, confirmedAt: _confirmedAt));
      expect(await buy(apiTrialPlan), PlanPurchaseOutcome.failed);
      expect(gateway.calls, isEmpty);
      expect(
        (await LocalSubscriptionRepository(
          store,
        ).read(_user.id))!.transactionId,
        'DEMO-TEST',
      );
    });

    test('status follows the signed-in account (logout / switch)', () async {
      make(_ScriptedGateway(const PaymentCancelled()));
      await LocalSubscriptionRepository(
        store,
      ).save(testSubscription(userId: _user.id, confirmedAt: _confirmedAt));
      expect(
        (await container.read(subscriptionStatusProvider.future))?.userId,
        7,
      );

      container
          .read(authSessionProvider.notifier)
          .setAuthenticated(
            user: const AuthUser(id: 8, mobile: '+919000000001'),
            isProfileComplete: true,
          );
      expect(await container.read(subscriptionStatusProvider.future), isNull);

      await container.read(authSessionProvider.notifier).expireSession();
      expect(await container.read(subscriptionStatusProvider.future), isNull);
    });
  });
}
