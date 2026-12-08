/// Production hardening (2026-12-08): production accepts LIVE keys only,
/// stored test-key orders are dropped there, demo/test code is unreachable
/// in production, money-safety paths (verify uncertain/failed, app killed,
/// double tap, 409, dismissed checkout) and date-only subscription dates.
library;

import 'dart:async';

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
import 'package:eyye24_app/features/subscription/presentation/providers/selected_plan_option_provider.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/confirmed_payment_success_screen.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/demo_payment_success_screen.dart';
import 'package:eyye24_app/features/subscription/presentation/screens/payment_screen.dart';
import 'package:eyye24_app/features/subscription/presentation/utils/subscription_dates.dart';

import '../../support/demo_test_doubles.dart';
import '../../support/razorpay_test_doubles.dart';
import '../../support/subscription_test_doubles.dart';
import '../auth/test_doubles.dart';

/// Illustrative only — not a real key.
const _liveKey = 'rzp_live_EXAMPLEKEY0002';
const _userId = 7;
final _now = DateTime.utc(2026, 12, 8, 10);

/// `GET /subscriptions/current` `data` in the confirmed real shape, with the
/// backend's midnight-UTC dates.
Map<String, dynamic> _activeCurrent() => {
  'is_active': true,
  'subscription': {
    'id': 77,
    'user_id': _userId,
    'plan_id': 1,
    'plan_name': 'Trial',
    'price': '1.00',
    'duration_days': 15,
    'start_date': '2026-12-08T00:00:00.000000Z',
    'expire_date': '2026-12-23T00:00:00.000000Z',
    'status': 'active',
    'transaction_id': 'pay_TEST000000002',
  },
};

PendingPaymentOrder _stored(
  String key, {
  PendingPaymentStage stage = PendingPaymentStage.created,
}) => PendingPaymentOrder(
  orderId: testOrderId,
  planId: 1,
  keyId: key,
  amountPaise: 100,
  currency: 'INR',
  createdAt: _now,
  stage: stage,
);

void main() {
  // -------------------------------------------------------------------------
  group('date-only subscription dates', () {
    test('midnight UTC is the same calendar date, with no time', () {
      expect(formatSubscriptionDate(DateTime.utc(2026, 12, 8)), '8 Dec 2026');
      expect(
        formatSubscriptionDate(DateTime.utc(2027, 1, 31, 23, 59)),
        '31 Jan 2027',
      );
    });

    test('the UTC calendar date is used whatever the instant\'s zone', () {
      // 8 Dec 00:00 UTC seen from a zone west of UTC is 7 Dec local; the
      // date shown must still be 8 Dec.
      final midnight = DateTime.utc(2026, 12, 8);
      expect(formatSubscriptionDate(midnight.toLocal()), '8 Dec 2026');
    });

    test('dates parsed from the backend keep their calendar day', () {
      final sub = parseCurrentSubscription(_activeCurrent(), userId: _userId)!;
      expect(formatSubscriptionDate(sub.startedAt!), '8 Dec 2026');
      expect(formatSubscriptionDate(sub.expiresAt!), '23 Dec 2026');
    });
  });

  // -------------------------------------------------------------------------
  group('production: demo and test are unreachable', () {
    test('for every flag / platform combination, never the demo', () {
      for (final flag in [true, false]) {
        for (final platform in [true, false]) {
          final provider = resolvePaymentProvider(
            razorpayTestRequested: flag,
            isProduction: true,
            isSupportedPlatform: platform,
          );
          expect(provider, isNot(PaymentProvider.localDemo));
          expect(allowedRazorpayKeyPrefixes(isProduction: true), ['rzp_live_']);
        }
      }
    });

    test('whatever provider is selected in production, the gateway is never '
        'the demo', () {
      for (final provider in PaymentProvider.values) {
        final c = ProviderContainer(
          overrides: [
            isProductionBuildProvider.overrideWithValue(true),
            paymentProviderProvider.overrideWithValue(provider),
          ],
        );
        addTearDown(c.dispose);
        final gateway = c.read(planPaymentGatewayProvider);
        expect(gateway, isNot(isA<LocalDemoPaymentGateway>()));
        expect(gateway.isDemo, isFalse, reason: '$provider');
      }
    });

    test('development keeps the test path behind the flag', () {
      expect(
        resolvePaymentProvider(
          razorpayTestRequested: true,
          isProduction: false,
          isSupportedPlatform: true,
        ),
        PaymentProvider.razorpay,
      );
      expect(allowedRazorpayKeyPrefixes(isProduction: false), ['rzp_test_']);
    });
  });

  // -------------------------------------------------------------------------
  group('stored orders and the build\'s key rules', () {
    test(
      'production store: a stored TEST-key order is dropped (deleted)',
      () async {
        final local = FakeLocalStore();
        await PendingPaymentStore(local).save(_userId, _stored(testKeyId));
        final store = PendingPaymentStore(
          local,
          acceptedKeyPrefixes: allowedRazorpayKeyPrefixes(isProduction: true),
        );
        expect(await store.read(_userId), isNull);
        expect(await local.read(PendingPaymentStore.keyFor(_userId)), isNull);
      },
    );

    test('production store: a stored LIVE-key order is kept', () async {
      final local = FakeLocalStore();
      await PendingPaymentStore(local).save(_userId, _stored(_liveKey));
      final store = PendingPaymentStore(
        local,
        acceptedKeyPrefixes: allowedRazorpayKeyPrefixes(isProduction: true),
      );
      expect((await store.read(_userId))?.keyId, _liveKey);
    });

    test('development store: a stored LIVE-key order is dropped, a test one '
        'kept', () async {
      final local = FakeLocalStore();
      final store = PendingPaymentStore(
        local,
        acceptedKeyPrefixes: allowedRazorpayKeyPrefixes(isProduction: false),
      );
      await PendingPaymentStore(local).save(_userId, _stored(_liveKey));
      expect(await store.read(_userId), isNull);
      await PendingPaymentStore(local).save(_userId, _stored(testKeyId));
      expect((await store.read(_userId))?.keyId, testKeyId);
    });

    test('the provider wires the production rule', () async {
      final local = FakeLocalStore();
      await PendingPaymentStore(local).save(_userId, _stored(testKeyId));
      final c = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(local),
          isProductionBuildProvider.overrideWithValue(true),
        ],
      );
      addTearDown(c.dispose);
      expect(await c.read(pendingPaymentStoreProvider).read(_userId), isNull);
    });

    test('production reconciler: a stale test-key order (even "submitted") is '
        'never asked about and no longer tracked', () async {
      final local = FakeLocalStore();
      await PendingPaymentStore(
        local,
      ).save(_userId, _stored(testKeyId, stage: PendingPaymentStage.submitted));
      final remote = FakeSubscriptionPaymentRemote()..onCurrent = (_) => null;
      final reconciler = RazorpaySubscriptionReconciler(
        remote: remote,
        pendingStore: PendingPaymentStore(
          local,
          acceptedKeyPrefixes: allowedRazorpayKeyPrefixes(isProduction: true),
        ),
      );
      expect(await reconciler.load(_userId), isNull);
      expect(remote.statusChecks, isEmpty);
    });
  });

  // -------------------------------------------------------------------------
  group('money safety with production (live-only) rules', () {
    late FakeSubscriptionPaymentRemote remote;
    late FakeCheckoutLauncher launcher;
    late FakeLocalStore local;

    PendingPaymentStore store() => PendingPaymentStore(
      local,
      acceptedKeyPrefixes: allowedRazorpayKeyPrefixes(isProduction: true),
    );

    /// A fresh gateway on the same device storage — a new instance is what
    /// the app has after being killed and restarted.
    RazorpayTestPaymentGateway gateway() => RazorpayTestPaymentGateway(
      remote: remote,
      launcher: launcher,
      pendingStore: store(),
      clock: () => _now,
      fallbackPrefill: () => (name: null, contact: null),
      sleep: (_) async {},
      allowedKeyPrefixes: allowedRazorpayKeyPrefixes(isProduction: true),
    );

    setUp(() {
      local = FakeLocalStore();
      remote = FakeSubscriptionPaymentRemote()
        ..onCreateOrder = ((_) => testOrder(keyId: _liveKey))
        ..onCurrent = ((_) => null);
      launcher = FakeCheckoutLauncher();
    });

    test('live key accepted: checkout opens with it; confirmed only by the '
        'backend; not test mode', () async {
      remote.onCurrent = (userId) =>
          parseCurrentSubscription(_activeCurrent(), userId: userId);
      final result = await gateway().pay(testTrialPlan, userId: _userId);
      expect(launcher.opened.single.toOptions()['key'], _liveKey);
      expect(result, isA<PaymentConfirmed>());
      expect((result as PaymentConfirmed).isTestMode, isFalse);
      expect(remote.verified, hasLength(1));
      expect(await store().read(_userId), isNull, reason: 'settled');
    });

    test(
      'verify times out -> "confirming", nothing activated, order kept as '
      'submitted; Pay again after a restart: no new order, no checkout',
      () async {
        remote.onVerify = (_) =>
            throw const RequestTimeoutException('timed out');
        final first = await gateway().pay(testTrialPlan, userId: _userId);
        expect(first, isA<PaymentPending>());
        expect((first as PaymentPending).message, paymentConfirmingMessage);
        expect(remote.currentReads, 0, reason: 'never confirmed by the app');
        expect((await store().read(_userId))?.isAwaitingConfirmation, isTrue);

        // App killed and restarted; the backend still says "pending".
        final again = await gateway().pay(testTrialPlan, userId: _userId);
        expect(again, isA<PaymentPending>());
        expect(
          remote.createdOrdersFor,
          hasLength(1),
          reason: 'no double order',
        );
        expect(launcher.opened, hasLength(1), reason: 'no second checkout');
        expect(remote.verified, hasLength(1), reason: 'verify never re-sent');
      },
    );

    test('verify uncertain, then the backend confirms -> the status check '
        'activates it with no new payment', () async {
      remote.onVerify = (_) => throw const NetworkException('offline');
      await gateway().pay(testTrialPlan, userId: _userId);
      remote
        ..onPaymentStatus = ((id) => paymentStatus(id, 'paid'))
        ..onCurrent = (userId) =>
            parseCurrentSubscription(_activeCurrent(), userId: userId);
      final reconciler = RazorpaySubscriptionReconciler(
        remote: remote,
        pendingStore: store(),
      );
      final subscription = await reconciler.load(_userId);
      expect(subscription?.isActiveFor(_userId, _now), isTrue);
      expect(await store().read(_userId), isNull);
      expect(remote.createdOrdersFor, hasLength(1));
      expect(launcher.opened, hasLength(1));
    });

    test('verify refused (422) -> failed with a fixed text, nothing '
        'activated; Pay again is blocked as "confirming"', () async {
      remote.onVerify = (_) => throw const ValidationException(
        'Signature mismatch from server',
        fieldErrors: {
          'razorpay_signature': ['invalid'],
        },
      );
      final result = await gateway().pay(testTrialPlan, userId: _userId);
      expect(result, isA<PaymentFailed>());
      final message = (result as PaymentFailed).message;
      expect(message, contains('don’t pay again'));
      expect(message, isNot(contains('Signature mismatch')));
      expect(remote.currentReads, 0);

      final again = await gateway().pay(testTrialPlan, userId: _userId);
      expect(again, isA<PaymentPending>());
      expect(launcher.opened, hasLength(1));
      expect(remote.createdOrdersFor, hasLength(1));
    });

    test(
      'app killed while checkout was open (no callback): next start, the '
      'backend says paid -> "confirming", no new order, no checkout',
      () async {
        // Checkout never returns: the app is killed.
        final never = Completer<RazorpayCheckoutResult>();
        launcher.result = (_) => never.future;
        unawaited(gateway().pay(testTrialPlan, userId: _userId));
        await pumpEventQueue();
        expect(launcher.opened, hasLength(1));
        expect((await store().read(_userId))?.orderId, testOrderId);

        remote.onPaymentStatus = (id) => paymentStatus(id, 'paid');
        launcher = FakeCheckoutLauncher();
        final result = await gateway().pay(testTrialPlan, userId: _userId);
        expect(result, isA<PaymentPending>());
        expect(remote.createdOrdersFor, hasLength(1));
        expect(launcher.opened, isEmpty);
        expect((await store().read(_userId))?.isAwaitingConfirmation, isTrue);
      },
    );

    test('app killed while checkout was open, backend says unpaid -> the SAME '
        'order is reopened (no second order)', () async {
      final never = Completer<RazorpayCheckoutResult>();
      launcher.result = (_) => never.future;
      unawaited(gateway().pay(testTrialPlan, userId: _userId));
      await pumpEventQueue();

      launcher = FakeCheckoutLauncher((_) => const RazorpayCheckoutCancelled());
      final result = await gateway().pay(testTrialPlan, userId: _userId);
      expect(result, isA<PaymentCancelled>());
      expect(remote.createdOrdersFor, hasLength(1));
      expect(launcher.opened.single.order.orderId, testOrderId);
      expect(launcher.opened.single.order.keyId, _liveKey);
    });

    test('double tap: a second pay() while the first is open is refused; one '
        'order, one checkout', () async {
      final gate = Completer<RazorpayCheckoutResult>();
      launcher.result = (_) => gate.future;
      final g = gateway();
      final first = g.pay(testTrialPlan, userId: _userId);
      await pumpEventQueue();
      final second = await g.pay(testTrialPlan, userId: _userId);
      expect(second, isA<PaymentFailed>());
      gate.complete(const RazorpayCheckoutCancelled());
      expect(await first, isA<PaymentCancelled>());
      expect(remote.createdOrdersFor, hasLength(1));
      expect(launcher.opened, hasLength(1));
    });

    test(
      '409 -> already active; no checkout, no retry, nothing stored',
      () async {
        remote.onCreateOrder = (_) => throw const ServerException(
          'An active subscription already exists.',
          statusCode: 409,
        );
        expect(
          await gateway().pay(testTrialPlan, userId: _userId),
          isA<PaymentAlreadyActive>(),
        );
        expect(remote.createdOrdersFor, hasLength(1));
        expect(launcher.opened, isEmpty);
        expect(await store().read(_userId), isNull);
      },
    );

    test('checkout dismissed -> cancelled; never verified; nothing '
        'activated; order kept for reuse', () async {
      launcher.result = (_) => const RazorpayCheckoutCancelled();
      expect(
        await gateway().pay(testTrialPlan, userId: _userId),
        isA<PaymentCancelled>(),
      );
      expect(remote.verified, isEmpty);
      expect(remote.currentReads, 0);
      expect((await store().read(_userId))?.isAwaitingConfirmation, isFalse);
    });

    test('payment failed -> the fixed text only', () async {
      launcher.result = (_) => const RazorpayCheckoutFailure(
        code: 2,
        description: 'Your bank said: card blocked (ref 12345)',
      );
      final result = await gateway().pay(testTrialPlan, userId: _userId);
      expect((result as PaymentFailed).message, paymentFailedMessage);
      expect(remote.verified, isEmpty);
    });
  });

  // -------------------------------------------------------------------------
  group('screens', () {
    late ProviderContainer container;

    Widget app({
      required bool production,
      required String initial,
      required FakeSubscriptionPaymentRemote remote,
      FakeLocalStore? store,
    }) {
      container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store ?? FakeLocalStore()),
          subscriptionClockProvider.overrideWithValue(() => _now),
          authLocalStorageProvider.overrideWithValue(FakeAuthLocalStorage()),
          isProductionBuildProvider.overrideWithValue(production),
          paymentProviderProvider.overrideWithValue(PaymentProvider.razorpay),
          subscriptionPaymentRemoteDataSourceProvider.overrideWithValue(remote),
          razorpayCheckoutLauncherProvider.overrideWithValue(
            FakeCheckoutLauncher(),
          ),
          razorpayConfirmSleepProvider.overrideWithValue((_) async {}),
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
              GoRoute(
                path: RoutePaths.securityDemoPaymentSuccess,
                builder: (_, _) => const DemoPaymentSuccessScreen(),
              ),
            ],
          ),
        ),
      );
    }

    testWidgets('success screen: "Started" and "Valid until" show the date '
        'only (no 5:30 AM)', (tester) async {
      final remote = FakeSubscriptionPaymentRemote()
        ..onCurrent = (userId) =>
            parseCurrentSubscription(_activeCurrent(), userId: userId);
      await tester.pumpWidget(
        app(
          production: true,
          initial: RoutePaths.securityPaymentConfirmed,
          remote: remote,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Payment Successful'), findsOneWidget);
      expect(find.text('Started'), findsOneWidget);
      expect(find.text('8 Dec 2026'), findsOneWidget);
      expect(find.text('Valid until'), findsOneWidget);
      expect(find.text('23 Dec 2026'), findsOneWidget);
      expect(find.textContaining(RegExp(r'\d:\d\d (AM|PM)')), findsNothing);
      expect(find.text('TEST MODE'), findsNothing);
    });

    testWidgets('production: the demo success screen draws nothing demo and '
        'goes Home', (tester) async {
      await tester.pumpWidget(
        app(
          production: true,
          initial: RoutePaths.securityDemoPaymentSuccess,
          remote: FakeSubscriptionPaymentRemote()..onCurrent = (_) => null,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('HOME STUB'), findsOneWidget);
      expect(find.textContaining('Demo'), findsNothing);
      expect(find.text('DEMO'), findsNothing);
    });

    testWidgets('development: the demo success screen is unchanged', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          production: false,
          initial: RoutePaths.securityDemoPaymentSuccess,
          remote: FakeSubscriptionPaymentRemote()..onCurrent = (_) => null,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Demo Payment Successful'), findsOneWidget);
    });

    testWidgets('production Payment screen: no TEST MODE notice, even with a '
        'stale test-key order on the device', (tester) async {
      final store = FakeLocalStore();
      await PendingPaymentStore(store).save(
        testAuthUserComplete.id,
        _stored(testKeyId, stage: PendingPaymentStage.submitted),
      );
      await tester.pumpWidget(
        app(
          production: true,
          initial: RoutePaths.securityPayment,
          remote: FakeSubscriptionPaymentRemote()..onCurrent = (_) => null,
          store: store,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('TEST MODE'), findsNothing);
      expect(find.text('Check Payment Status'), findsNothing);
      expect(find.text('Pay Now'), findsOneWidget);
    });
  });
}
