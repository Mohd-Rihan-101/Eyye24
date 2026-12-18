/// Live payments (2026-12-05): production builds use Razorpay only (test or
/// live key from the backend), the demo is unreachable there, test-mode
/// texts depend on the key, the real `/subscriptions/current` shape, and the
/// 409 from create-order.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/subscription/data/local_demo_payment_gateway.dart';
import 'package:eyye24_app/features/subscription/data/local_subscription_repository.dart';
import 'package:eyye24_app/features/subscription/data/payment_providers.dart';
import 'package:eyye24_app/features/subscription/data/pending_payment_store.dart';
import 'package:eyye24_app/features/subscription/data/razorpay_test_payment_gateway.dart';
import 'package:eyye24_app/features/subscription/domain/payment.dart';
import 'package:eyye24_app/features/subscription/domain/payment_backend_contract.dart';
import 'package:eyye24_app/features/subscription/domain/payment_provider.dart';
import 'package:eyye24_app/features/subscription/domain/razorpay_payment.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/plan_purchase_controller.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/selected_plan_option_provider.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/subscription_status_provider.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/confirmed_payment_success_screen.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/payment_screen.dart';

import '../../support/demo_test_doubles.dart';
import '../../support/razorpay_test_doubles.dart';
import '../../support/subscription_test_doubles.dart';
import '../auth/test_doubles.dart';

/// Illustrative only — not a real key.
const _liveKey = 'rzp_live_EXAMPLEKEY0001';
final _now = DateTime.utc(2026, 12, 5, 10);

/// `GET /subscriptions/current` `data` in the CONFIRMED real shape.
Map<String, dynamic> realActiveCurrent({
  String expireDate = '2026-12-20T10:00:00.000000Z',
}) => {
  'is_active': true,
  'subscription': {
    'id': 77,
    'user_id': 7,
    'plan_id': 1,
    'plan_name': 'Trial',
    'price': '1.00',
    'duration_days': 15,
    'start_date': '2026-12-05T10:00:00.000000Z',
    'expire_date': expireDate,
    'status': 'active',
    'auto_renew': false,
    'cancelled_at': null,
    'renewed_at': null,
    'remarks': null,
    'transaction_id': 'pay_TEST000000001',
  },
};

// CHANGED 2026-12-08 (production hardening): production accepts LIVE keys
// only (was test or live).
const _productionPrefixes = ['rzp_live_'];

void main() {
  // -------------------------------------------------------------------------
  group('production: the demo is unreachable', () {
    test('resolvePaymentProvider never returns localDemo in production', () {
      for (final flag in [true, false]) {
        for (final platform in [true, false]) {
          expect(
            resolvePaymentProvider(
              razorpayTestRequested: flag,
              isProduction: true,
              isSupportedPlatform: platform,
            ),
            isNot(PaymentProvider.localDemo),
            reason: 'flag=$flag platform=$platform',
          );
        }
      }
    });

    test('a production build (no Razorpay flag) wires Razorpay, never the '
        'demo gateway', () {
      final c = ProviderContainer(
        overrides: [isProductionBuildProvider.overrideWithValue(true)],
      );
      addTearDown(c.dispose);
      expect(c.read(paymentProviderProvider), PaymentProvider.razorpay);
      expect(
        c.read(planPaymentGatewayProvider),
        isA<RazorpayTestPaymentGateway>(),
      );
    });

    test('even if localDemo were forced in production, the demo gateway is '
        'not returned and purchases are refused', () async {
      final c = ProviderContainer(
        overrides: [
          isProductionBuildProvider.overrideWithValue(true),
          paymentProviderProvider.overrideWithValue(PaymentProvider.localDemo),
        ],
      );
      addTearDown(c.dispose);
      final gateway = c.read(planPaymentGatewayProvider);
      expect(gateway, isNot(isA<LocalDemoPaymentGateway>()));
      expect(gateway.isDemo, isFalse);
      expect(await gateway.pay(testTrialPlan, userId: 7), isA<PaymentFailed>());
    });

    test(
      'a device-saved demo plan never counts as active in production',
      () async {
        final store = FakeLocalStore();
        await LocalSubscriptionRepository(store).save(
          testSubscription(userId: testAuthUserComplete.id, confirmedAt: _now),
        );
        final c = ProviderContainer(
          overrides: [
            localStoreProvider.overrideWithValue(store),
            subscriptionClockProvider.overrideWithValue(() => _now),
            isProductionBuildProvider.overrideWithValue(true),
            paymentProviderProvider.overrideWithValue(
              PaymentProvider.localDemo,
            ),
          ],
        );
        addTearDown(c.dispose);
        c
            .read(authSessionProvider.notifier)
            .setAuthenticated(
              user: testAuthUserComplete,
              isProfileComplete: true,
            );
        expect(await c.read(subscriptionStatusProvider.future), isNull);
      },
    );

    test('development builds keep the labelled demo (unchanged)', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(paymentProviderProvider), PaymentProvider.localDemo);
      expect(
        c.read(planPaymentGatewayProvider),
        isA<LocalDemoPaymentGateway>(),
      );
    });
  });

  // -------------------------------------------------------------------------
  group('key prefixes', () {
    // CHANGED 2026-12-08: was "production accepts test or live".
    test('production accepts live only; other builds test only', () {
      expect(allowedRazorpayKeyPrefixes(isProduction: true), ['rzp_live_']);
      expect(allowedRazorpayKeyPrefixes(isProduction: false), ['rzp_test_']);
    });

    String? check(String key, List<String> prefixes) => validateRazorpayOrder(
      testOrder(keyId: key),
      expectedAmountPaise: 100,
      allowedKeyPrefixes: prefixes,
    );

    // CHANGED 2026-12-08: was "production: rzp_live_ and rzp_test_
    // accepted". A test key in production is now refused.
    test('production: rzp_live_ accepted; rzp_test_ refused with the fixed '
        '"temporarily unavailable" text', () {
      expect(check(_liveKey, _productionPrefixes), isNull);
      expect(check(testKeyId, _productionPrefixes), paymentsUnavailableMessage);
      expect(paymentsUnavailableMessage, contains('No payment was taken'));
    });

    test('production: any other prefix is refused', () {
      for (final key in [
        'rzp_xyz_ABC',
        'rzp_LIVE_ABC',
        'live_ABC',
        'something',
        ' rzp_live_ABC',
      ]) {
        expect(check(key, _productionPrefixes), isNotNull, reason: key);
      }
      // An empty key never even becomes an order.
      expect(
        () => RazorpayOrder.fromData(createOrderJson(key: '')),
        throwsA(isA<FormatException>()),
      );
    });

    test('non-production (default): a live key is still refused', () {
      expect(
        validateRazorpayOrder(
          testOrder(keyId: _liveKey),
          expectedAmountPaise: 100,
        ),
        isNotNull,
      );
    });

    test('every other order check still applies to a live key', () {
      expect(
        validateRazorpayOrder(
          testOrder(keyId: _liveKey, amountPaise: 200),
          expectedAmountPaise: 100,
          allowedKeyPrefixes: _productionPrefixes,
        ),
        contains('price'),
      );
      expect(
        validateRazorpayOrder(
          testOrder(keyId: _liveKey, currency: 'USD'),
          expectedAmountPaise: 100,
          allowedKeyPrefixes: _productionPrefixes,
        ),
        isNotNull,
      );
    });
  });

  // -------------------------------------------------------------------------
  group('real /subscriptions/current shape', () {
    test('reads plan, price (rupees -> paise), dates (UTC) and '
        'transaction_id', () {
      final s = parseCurrentSubscription(realActiveCurrent(), userId: 7)!;
      expect(s.serverIsActive, isTrue);
      expect(s.planId, '1');
      expect(s.planName, 'Trial');
      expect(s.amountPaise, 100);
      expect(s.durationDays, 15);
      expect(s.startedAt, DateTime.utc(2026, 12, 5, 10));
      expect(s.expiresAt, DateTime.utc(2026, 12, 20, 10));
      expect(s.expiresAt!.isUtc, isTrue);
      expect(s.transactionId, 'pay_TEST000000001');
    });

    test('expire_date without a zone is taken as UTC, not phone time', () {
      final s = parseCurrentSubscription(
        realActiveCurrent(expireDate: '2026-12-20 10:00:00'),
        userId: 7,
      )!;
      expect(s.expiresAt, DateTime.utc(2026, 12, 20, 10));
    });

    test('expire_date with an offset is converted to UTC', () {
      final s = parseCurrentSubscription(
        realActiveCurrent(expireDate: '2026-12-20T15:30:00+05:30'),
        userId: 7,
      )!;
      expect(s.expiresAt, DateTime.utc(2026, 12, 20, 10));
    });

    test('is_active still decides; status/expire_date never do', () {
      final active = parseCurrentSubscription(
        realActiveCurrent(expireDate: '2020-01-01T00:00:00Z'),
        userId: 7,
      )!;
      expect(active.isActiveFor(7, _now), isTrue);
      expect(
        parseCurrentSubscription({
          ...realActiveCurrent(),
          'is_active': false,
        }, userId: 7),
        isNull,
      );
    });
  });

  // -------------------------------------------------------------------------
  group('gateway with production key rules', () {
    late FakeSubscriptionPaymentRemote remote;
    late FakeCheckoutLauncher launcher;
    late PendingPaymentStore pending;

    RazorpayTestPaymentGateway gateway({
      List<String> prefixes = _productionPrefixes,
    }) => RazorpayTestPaymentGateway(
      remote: remote,
      launcher: launcher,
      pendingStore: pending,
      clock: () => _now,
      fallbackPrefill: () => (name: null, contact: null),
      sleep: (_) async {},
      allowedKeyPrefixes: prefixes,
    );

    setUp(() {
      remote = FakeSubscriptionPaymentRemote()
        ..onCurrent = (userId) =>
            parseCurrentSubscription(realActiveCurrent(), userId: userId);
      launcher = FakeCheckoutLauncher();
      pending = PendingPaymentStore(FakeLocalStore());
    });

    test('live key: checkout opens with the backend key; the confirmation '
        'is NOT test mode', () async {
      remote.onCreateOrder = (_) => testOrder(keyId: _liveKey);
      final result = await gateway().pay(testTrialPlan, userId: 7);
      expect(launcher.opened.single.toOptions()['key'], _liveKey);
      expect(result, isA<PaymentConfirmed>());
      expect((result as PaymentConfirmed).isTestMode, isFalse);
    });

    // CHANGED 2026-12-08: was "test key: the confirmation IS test mode"
    // under production rules. Production now refuses a test key; the
    // test-mode confirmation is kept below under development rules.
    test('test key in production: refused before checkout with the fixed '
        'text; nothing stored, nothing verified, nothing activated', () async {
      remote.onCreateOrder = (_) => testOrder(keyId: testKeyId);
      final result = await gateway().pay(testTrialPlan, userId: 7);
      expect(result, isA<PaymentFailed>());
      expect((result as PaymentFailed).message, paymentsUnavailableMessage);
      expect(launcher.opened, isEmpty);
      expect(remote.verified, isEmpty);
      expect(remote.currentReads, 0);
      expect(await pending.read(7), isNull);
    });

    test('development rules: a test key still pays, and the confirmation IS '
        'test mode', () async {
      final result = await gateway(
        prefixes: const ['rzp_test_'],
      ).pay(testTrialPlan, userId: 7);
      expect((result as PaymentConfirmed).isTestMode, isTrue);
      expect(launcher.opened.single.toOptions()['key'], testKeyId);
    });

    test('unknown prefix in production: refused, no checkout, nothing '
        'stored', () async {
      remote.onCreateOrder = (_) => testOrder(keyId: 'rzp_xyz_ABC');
      expect(
        await gateway().pay(testTrialPlan, userId: 7),
        isA<PaymentFailed>(),
      );
      expect(launcher.opened, isEmpty);
      expect(await pending.read(7), isNull);
    });

    test('development rules: a live key is refused before checkout', () async {
      remote.onCreateOrder = (_) => testOrder(keyId: _liveKey);
      expect(
        await gateway(
          prefixes: const ['rzp_test_'],
        ).pay(testTrialPlan, userId: 7),
        isA<PaymentFailed>(),
      );
      expect(launcher.opened, isEmpty);
    });

    test('409 from create-order -> PaymentAlreadyActive; no checkout, no '
        'retry of create-order, nothing stored', () async {
      remote.onCreateOrder = (_) => throw const ServerException(
        'An active subscription already exists.',
        statusCode: 409,
      );
      expect(
        await gateway().pay(testTrialPlan, userId: 7),
        isA<PaymentAlreadyActive>(),
      );
      expect(remote.createdOrdersFor, hasLength(1));
      expect(launcher.opened, isEmpty);
      expect(await pending.read(7), isNull);
    });
  });

  // -------------------------------------------------------------------------
  group('controller: 409 handling', () {
    late FakeSubscriptionPaymentRemote remote;
    late ProviderContainer c;

    setUp(() {
      remote = FakeSubscriptionPaymentRemote()..onCurrent = (_) => null;
      remote.onCreateOrder = (_) => throw const ServerException(
        'An active subscription already exists.',
        statusCode: 409,
      );
      c = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(FakeLocalStore()),
          subscriptionClockProvider.overrideWithValue(() => _now),
          authLocalStorageProvider.overrideWithValue(FakeAuthLocalStorage()),
          isProductionBuildProvider.overrideWithValue(true),
          paymentProviderProvider.overrideWithValue(PaymentProvider.razorpay),
          subscriptionPaymentRemoteDataSourceProvider.overrideWithValue(remote),
          razorpayCheckoutLauncherProvider.overrideWithValue(
            FakeCheckoutLauncher(),
          ),
          razorpayConfirmSleepProvider.overrideWithValue((_) async {}),
          // Buying is admin-only; this account is a Safe Circle admin.
          planAdminOverride,
        ],
      );
      addTearDown(c.dispose);
      c
          .read(authSessionProvider.notifier)
          .setAuthenticated(
            user: testAuthUserComplete,
            isProfileComplete: true,
          );
    });

    test('server confirms the plan -> alreadyActive, calm notice, no error, '
        'subscription refreshed', () async {
      // The cached status says "none" (e.g. bought on the website since).
      await c.read(subscriptionStatusProvider.future);
      remote.onCurrent = (userId) =>
          parseCurrentSubscription(realActiveCurrent(), userId: userId);

      final outcome = await c
          .read(planPurchaseProvider.notifier)
          .purchase(apiTrialPlan);

      expect(outcome, PlanPurchaseOutcome.alreadyActive);
      final state = c.read(planPurchaseProvider);
      expect(state.error, isNull);
      expect(state.isAlreadyActive, isTrue);
      expect(state.notice, contains('already have an active plan'));
      expect(
        c
            .read(subscriptionStatusProvider)
            .value
            ?.isActiveFor(testAuthUserComplete.id, _now),
        isTrue,
      );
      expect(remote.createdOrdersFor, hasLength(1), reason: 'no retry');
    });

    test(
      'server does not (yet) confirm it -> calm pending, not an error',
      () async {
        final outcome = await c
            .read(planPurchaseProvider.notifier)
            .purchase(apiTrialPlan);
        expect(outcome, PlanPurchaseOutcome.pending);
        expect(c.read(planPurchaseProvider).error, isNull);
        expect(c.read(planPurchaseProvider).isPending, isTrue);
      },
    );
  });

  // -------------------------------------------------------------------------
  group('screens: test texts only for a test key', () {
    late ProviderContainer container;
    late FakeSubscriptionPaymentRemote remote;

    Widget app({
      required bool production,
      String initial = RoutePaths.securityPayment,
      FakeLocalStore? store,
      FakeCheckoutLauncher? launcher,
      void Function(FakeSubscriptionPaymentRemote r)? backend,
    }) {
      remote = FakeSubscriptionPaymentRemote()..onCurrent = (_) => null;
      backend?.call(remote);
      container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store ?? FakeLocalStore()),
          subscriptionClockProvider.overrideWithValue(() => _now),
          authLocalStorageProvider.overrideWithValue(FakeAuthLocalStorage()),
          isProductionBuildProvider.overrideWithValue(production),
          paymentProviderProvider.overrideWithValue(PaymentProvider.razorpay),
          subscriptionPaymentRemoteDataSourceProvider.overrideWithValue(remote),
          razorpayCheckoutLauncherProvider.overrideWithValue(
            launcher ?? FakeCheckoutLauncher(),
          ),
          razorpayConfirmSleepProvider.overrideWithValue((_) async {}),
          // Buying is admin-only; this account is a Safe Circle admin.
          planAdminOverride,
        ],
      );
      addTearDown(container.dispose);
      container
          .read(authSessionProvider.notifier)
          .setAuthenticated(
            user: testAuthUserComplete,
            isProfileComplete: true,
          );
      container.read(selectedPlanOptionProvider.notifier).select(apiTrialPlan);
      return UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: GoRouter(
            initialLocation: initial,
            routes: [
              GoRoute(
                path: RoutePaths.home,
                builder: (_, _) => const Scaffold(body: Text('HOME STUB')),
              ),
              GoRoute(
                path: RoutePaths.securityPayment,
                builder: (_, _) => const PaymentScreen(),
              ),
              GoRoute(
                path: RoutePaths.securityPaymentConfirmed,
                builder: (_, _) => const ConfirmedPaymentSuccessScreen(),
              ),
            ],
          ),
        ),
      );
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    PendingPaymentOrder storedOrder(String key) => PendingPaymentOrder(
      orderId: testOrderId,
      planId: 1,
      keyId: key,
      amountPaise: 100,
      currency: 'INR',
      createdAt: _now,
    );

    testWidgets('production, no order yet: no test notice', (tester) async {
      await tester.pumpWidget(app(production: true));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('razorpay-test-mode')), findsNothing);
      expect(find.textContaining('TEST MODE'), findsNothing);
      expect(find.text('Pay Now'), findsOneWidget);
    });

    // CHANGED 2026-12-08: was "production, stored order with a TEST key:
    // test notice". Production now drops such an order (e.g. one left by
    // the 1.0.0+2 internal build) and shows nothing test-related.
    testWidgets('production, stored order with a TEST key: dropped, no test '
        'notice, no "being confirmed", Pay Now enabled', (tester) async {
      final store = FakeLocalStore();
      await PendingPaymentStore(store).save(
        testAuthUserComplete.id,
        PendingPaymentOrder(
          orderId: testOrderId,
          planId: 1,
          keyId: testKeyId,
          amountPaise: 100,
          currency: 'INR',
          createdAt: _now,
          stage: PendingPaymentStage.submitted,
        ),
      );
      await tester.pumpWidget(app(production: true, store: store));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('razorpay-test-mode')), findsNothing);
      expect(find.textContaining('TEST MODE'), findsNothing);
      expect(find.byKey(const ValueKey('payment-pending')), findsNothing);
      expect(find.text('Check Payment Status'), findsNothing);
      expect(
        await store.read(PendingPaymentStore.keyFor(testAuthUserComplete.id)),
        isNull,
      );
      // Nobody asks the server about a test order in production.
      expect(remote.statusChecks, isEmpty);
    });

    testWidgets('production, stored order with a LIVE key: nothing '
        'test-related', (tester) async {
      final store = FakeLocalStore();
      await PendingPaymentStore(
        store,
      ).save(testAuthUserComplete.id, storedOrder(_liveKey));
      await tester.pumpWidget(app(production: true, store: store));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('razorpay-test-mode')), findsNothing);
      expect(find.textContaining('TEST MODE'), findsNothing);
    });

    testWidgets('development: test notice as before', (tester) async {
      await tester.pumpWidget(app(production: false));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('razorpay-test-mode')), findsOneWidget);
    });

    testWidgets('live-key payment success: no TEST MODE badge, no test '
        'texts, plain "Amount"', (tester) async {
      await tester.pumpWidget(
        app(
          production: true,
          backend: (r) => r..onCreateOrder = (_) => testOrder(keyId: _liveKey),
        ),
      );
      await tester.pumpAndSettle();
      // The app has loaded "no plan" first; the server is active afterwards.
      container.read(subscriptionStatusProvider);
      await tester.pumpAndSettle();
      remote.onCurrent = (userId) =>
          parseCurrentSubscription(realActiveCurrent(), userId: userId);
      await tap(tester, find.text('Pay Now'));

      expect(find.text('Payment Successful'), findsOneWidget);
      expect(find.text('TEST MODE'), findsNothing);
      expect(find.textContaining('test-mode'), findsNothing);
      expect(find.text('Amount (test)'), findsNothing);
      expect(find.text('Amount'), findsOneWidget);
      expect(find.text('Valid until'), findsOneWidget);
    });

    // CHANGED 2026-12-08: ran with production: true. Production no longer
    // accepts a test key, so the test-mode success screen is a development
    // build feature; the production side is covered by the test below.
    testWidgets('development, test-key payment success: TEST MODE badge and '
        'test texts', (tester) async {
      await tester.pumpWidget(app(production: false));
      await tester.pumpAndSettle();
      // The app has loaded "no plan" first; the server is active afterwards.
      container.read(subscriptionStatusProvider);
      await tester.pumpAndSettle();
      remote.onCurrent = (userId) =>
          parseCurrentSubscription(realActiveCurrent(), userId: userId);
      await tap(tester, find.text('Pay Now'));

      expect(find.text('Payment Successful'), findsOneWidget);
      expect(find.text('TEST MODE'), findsOneWidget);
      expect(find.text('Amount (test)'), findsOneWidget);
    });

    testWidgets('production, backend returns a TEST key: fixed "temporarily '
        'unavailable" text, no checkout, no success, no test texts', (
      tester,
    ) async {
      final launcher = FakeCheckoutLauncher();
      await tester.pumpWidget(
        app(
          production: true,
          launcher: launcher,
          backend: (r) => r..onCreateOrder = (_) => testOrder(keyId: testKeyId),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('Pay Now'));

      expect(find.text(paymentsUnavailableMessage), findsOneWidget);
      expect(launcher.opened, isEmpty);
      expect(remote.verified, isEmpty);
      expect(find.text('Payment Successful'), findsNothing);
      expect(find.textContaining('TEST MODE'), findsNothing);
      expect(find.textContaining('test'), findsNothing);
      // Retry is offered (the backend may be switched to live meanwhile).
      expect(find.text('Retry Payment'), findsOneWidget);
    });

    testWidgets('409: calm notice, no error text, Pay Now disabled', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          production: true,
          backend: (r) => r
            ..onCreateOrder = (_) => throw const ServerException(
              'An active subscription already exists.',
              statusCode: 409,
            ),
        ),
      );
      await tester.pumpAndSettle();
      // The app has loaded "no plan" first; the server is active afterwards.
      container.read(subscriptionStatusProvider);
      await tester.pumpAndSettle();
      remote.onCurrent = (userId) =>
          parseCurrentSubscription(realActiveCurrent(), userId: userId);
      await tap(tester, find.text('Pay Now'));

      expect(
        find.textContaining('already have an active plan'),
        findsOneWidget,
      );
      expect(find.text('Retry Payment'), findsNothing);
      expect(find.textContaining('An active subscription'), findsNothing);
      final button = tester.widget<ElevatedButton>(
        find.ancestor(
          of: find.text('Pay Now'),
          matching: find.byType(ElevatedButton),
        ),
      );
      expect(button.onPressed, isNull);
    });
  });
}
