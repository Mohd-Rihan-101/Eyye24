import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/subscription/data/local_demo_payment_gateway.dart';
import 'package:eyye24_app/features/subscription/data/local_subscription_repository.dart';
import 'package:eyye24_app/features/subscription/data/payment_providers.dart';
import 'package:eyye24_app/features/subscription/data/pending_payment_store.dart';
import 'package:eyye24_app/features/subscription/data/razorpay_test_payment_gateway.dart';
import 'package:eyye24_app/features/subscription/domain/payment.dart';
import 'package:eyye24_app/features/subscription/domain/payment_provider.dart';
import 'package:eyye24_app/features/subscription/domain/plan_checkout.dart';
import 'package:eyye24_app/features/subscription/domain/razorpay_payment.dart';
import 'package:eyye24_app/features/subscription/domain/user_subscription.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/plan_purchase_controller.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/subscription_status_provider.dart';

import '../../support/demo_test_doubles.dart';
import '../../support/razorpay_test_doubles.dart';
import '../../support/subscription_test_doubles.dart';
import '../auth/test_doubles.dart';

const _userId = 7;
const _user = AuthUser(
  id: _userId,
  mobile: '+919876543210',
  name: 'Asha',
  email: 'asha@example.com',
);
final _now = DateTime.utc(2026, 11, 20, 10);

/// The plans exactly as `GET /plans` returns them (ids 1 and 2).
final _trial = apiTrialPlan.checkoutPlan;
final _family = apiFamilyPlan.checkoutPlan;

PendingPaymentOrder _stored({
  String orderId = testOrderId,
  int planId = 1,
  int amount = 100,
  DateTime? createdAt,
  PendingPaymentStage stage = PendingPaymentStage.created,
}) => PendingPaymentOrder(
  orderId: orderId,
  planId: planId,
  keyId: testKeyId,
  amountPaise: amount,
  currency: 'INR',
  createdAt: createdAt ?? _now,
  stage: stage,
);

void main() {
  late FakeSubscriptionPaymentRemote remote;
  late FakeCheckoutLauncher launcher;
  late FakeLocalStore store;
  late PendingPaymentStore pending;
  late List<Duration> slept;
  late DateTime now;

  RazorpayTestPaymentGateway newGateway() => RazorpayTestPaymentGateway(
    remote: remote,
    launcher: launcher,
    pendingStore: pending,
    clock: () => now,
    fallbackPrefill: () => (name: _user.name, contact: _user.mobile),
    sleep: (d) async => slept.add(d),
  );

  late RazorpayTestPaymentGateway gateway;

  setUp(() {
    remote = FakeSubscriptionPaymentRemote();
    launcher = FakeCheckoutLauncher();
    store = FakeLocalStore();
    pending = PendingPaymentStore(store);
    slept = [];
    now = _now;
    gateway = newGateway();
  });

  Future<PaymentResult> pay([CheckoutPlan? plan]) =>
      gateway.pay(plan ?? _trial, userId: _userId);

  group(
    'RazorpayTestPaymentGateway: order -> checkout -> verify -> current',
    () {
      test('is not the demo and labels subscriptions razorpay_test', () {
        expect(gateway.isDemo, isFalse);
        expect(gateway.source, razorpayPaymentSource);
      });

      test('Trial: plan id 1 -> checkout with the server key, paise amount '
          'and create-order prefill -> verify -> is_active', () async {
        final result = await pay();

        expect(remote.createdOrdersFor, [1]);
        final opened = launcher.opened.single;
        expect(opened.order.orderId, testOrderId);
        expect(opened.order.keyId, testKeyId);
        expect(opened.order.amountPaise, 100);
        expect(opened.order.currency, 'INR');
        expect(opened.prefillName, testCustomerName);
        expect(opened.prefillContact, testCustomerMobile);

        final verified = remote.verified.single;
        expect(verified.paymentId, testPaymentId);
        expect(verified.orderId, testOrderId);
        expect(verified.signature, testSignature);
        expect(remote.currentReads, 1);
        expect(slept, isEmpty, reason: 'active at once: no polling');

        expect(result, isA<PaymentConfirmed>());
        final confirmed = result as PaymentConfirmed;
        expect(confirmed.subscription!.source, razorpayPaymentSource);
        expect(confirmed.subscription!.serverIsActive, isTrue);
        expect(
          confirmed.subscription!.expiresAt,
          DateTime.utc(2026, 12, 1, 10),
        );
        // The backend sent no payment id: the in-memory checkout one is shown.
        expect(confirmed.transactionId, testPaymentId);
        expect(await pending.read(_userId), isNull, reason: 'settled');
      });

      test('Family: order for plan id 2, 19900 paise; missing details are '
          'filled from the plan just bought', () async {
        remote.onCurrent = (userId) => serverSubscription(userId: userId);
        final result = await pay(_family);
        expect(remote.createdOrdersFor, [2]);
        expect(launcher.opened.single.order.amountPaise, 19900);
        final sub = (result as PaymentConfirmed).subscription!;
        expect(sub.totalUsers, 2);
        expect(sub.amountPaise, 19900);
      });

      test('the order is saved as pending BEFORE checkout opens, with only '
          'non-secret reopen data', () async {
        PendingPaymentOrder? seenWhileOpen;
        launcher.result = (request) async {
          seenWhileOpen = await pending.read(_userId);
          return const RazorpayCheckoutCancelled();
        };
        await pay();
        expect(seenWhileOpen?.orderId, testOrderId);
        expect(seenWhileOpen?.planId, 1);
        expect(seenWhileOpen?.keyId, testKeyId);
        expect(seenWhileOpen?.amountPaise, 100);
        expect(seenWhileOpen?.stage, PendingPaymentStage.created);
      });

      test('create-order 404 -> failed; checkout never opens', () async {
        remote.onCreateOrder = (_) =>
            throw const ServerException('Not Found', statusCode: 404);
        final result = await pay();
        expect((result as PaymentFailed).message, contains('isn’t available'));
        expect(launcher.opened, isEmpty);
        expect(store.values, isEmpty);
      });

      test('create-order network error -> failed, checkout never opens, and '
          'create-order is NOT retried', () async {
        remote.onCreateOrder = (_) => throw const NetworkException('offline');
        expect(await pay(), isA<PaymentFailed>());
        expect(launcher.opened, isEmpty);
        expect(remote.createdOrdersFor, hasLength(1));
      });

      test('create-order 422 (Laravel shape) for plan_id -> a safe message, '
          'never the raw backend text', () async {
        remote.onCreateOrder = (_) => throw const ValidationException(
          'The selected plan id is invalid.',
          fieldErrors: {
            'plan_id': ['The selected plan id is invalid.'],
          },
        );
        final message = ((await pay()) as PaymentFailed).message;
        expect(message, contains('not available any more'));
        expect(message, isNot(contains('selected plan id')));
      });

      test('create-order 422 for any other field -> generic message, raw '
          'text never shown', () async {
        remote.onCreateOrder = (_) => throw const ValidationException(
          'SQLSTATE[23000]: Integrity constraint violation',
          fieldErrors: {
            'user': ['broken'],
          },
        );
        final message = ((await pay()) as PaymentFailed).message;
        expect(message, contains('couldn’t start the payment'));
        expect(message, isNot(contains('SQLSTATE')));
      });

      test('create-order with a raw backend message on success:false -> '
          'never shown verbatim', () async {
        remote.onCreateOrder = (_) => throw const ServerException(
          'Undefined index: plan',
          statusCode: 200,
        );
        final message = ((await pay()) as PaymentFailed).message;
        expect(message, isNot(contains('Undefined index')));
      });

      test(
        'create-order 401 -> unauthorized (session ends), no checkout',
        () async {
          remote.onCreateOrder = (_) => throw const UnauthorizedException(
            'Unauthenticated.',
            statusCode: 401,
          );
          expect(await pay(), isA<PaymentUnauthorized>());
          expect(launcher.opened, isEmpty);
        },
      );

      test(
        'a LIVE key from the server -> refused; checkout never opens',
        () async {
          remote.onCreateOrder = (_) => testOrder(keyId: 'rzp_live_EXAMPLE');
          final result = await pay();
          // CHANGED 2026-12-08: wording only (was 'No payment was started').
          expect((result as PaymentFailed).message, paymentsUnavailableMessage);
          expect(launcher.opened, isEmpty);
          expect(store.values, isEmpty, reason: 'never saved for reuse');
        },
      );

      test('server amount differs from the shown price -> refused', () async {
        remote.onCreateOrder = (_) => testOrder(amountPaise: 9900);
        expect(await pay(), isA<PaymentFailed>());
        expect(launcher.opened, isEmpty);
      });

      // CHANGED 2026-12-08: expected Razorpay's own reason in the message.
      // Only the fixed app text is shown now (no raw external text).
      test('checkout failure -> failed with the fixed text (never Razorpay\'s '
          'own reason); never verified; order KEPT (a late UPI capture is '
          'still reconciled)', () async {
        launcher.result = (_) =>
            const RazorpayCheckoutFailure(description: 'Card declined');
        final result = await pay();
        expect((result as PaymentFailed).message, paymentFailedMessage);
        expect(result.message, isNot(contains('Card declined')));
        expect(remote.verified, isEmpty);
        expect(remote.currentReads, 0);
        final kept = await pending.read(_userId);
        expect(kept?.orderId, testOrderId);
        expect(kept?.isAwaitingConfirmation, isFalse);
      });

      test('checkout cancelled -> cancelled; never verified; order kept for '
          'reuse', () async {
        launcher.result = (_) => const RazorpayCheckoutCancelled();
        expect(await pay(), isA<PaymentCancelled>());
        expect(remote.verified, isEmpty);
        expect((await pending.read(_userId))?.orderId, testOrderId);
      });

      test('external wallet -> failed; never verified', () async {
        launcher.result = (_) => const RazorpayCheckoutExternalWallet('paytm');
        expect(await pay(), isA<PaymentFailed>());
        expect(remote.verified, isEmpty);
      });

      test('launcher throws -> failed, no crash', () async {
        launcher.result = (_) => throw StateError('plugin');
        expect(await pay(), isA<PaymentFailed>());
      });

      test('backend rejects the signature (422) -> failed; order kept as '
          'submitted for reconciliation; subscription never read', () async {
        remote.onVerify = (_) => throw const ValidationException(
          'The razorpay signature field is required.',
          fieldErrors: {
            'razorpay_signature': ['The razorpay signature field is required.'],
          },
        );
        final result = await pay();
        expect(result, isA<PaymentFailed>());
        expect(
          (result as PaymentFailed).message,
          isNot(contains('razorpay signature field')),
        );
        expect(remote.currentReads, 0);
        final kept = await pending.read(_userId);
        expect(kept?.orderId, testOrderId);
        expect(kept?.isAwaitingConfirmation, isTrue);
      });

      test(
        'verify 2xx with success:false -> failed (a definite refusal)',
        () async {
          remote.onVerify = (_) => throw const ServerException(
            'Signature mismatch',
            statusCode: 200,
          );
          expect(await pay(), isA<PaymentFailed>());
          expect(remote.currentReads, 0);
        },
      );

      test(
        'duplicate verification (409 already processed) -> not a success',
        () async {
          remote.onVerify = (_) => throw const ServerException(
            'Payment already verified.',
            statusCode: 409,
          );
          expect(await pay(), isA<PaymentFailed>());
        },
      );

      test(
        'verify unreachable -> PENDING, order kept, verify NOT retried',
        () async {
          remote.onVerify = (_) =>
              throw const RequestTimeoutException('timeout');
          expect(await pay(), isA<PaymentPending>());
          expect(remote.verified, hasLength(1));
          expect((await pending.read(_userId))?.isAwaitingConfirmation, isTrue);
        },
      );

      test(
        'verify 401 -> unauthorized; the order is kept for after sign-in',
        () async {
          remote.onVerify = (_) => throw const UnauthorizedException(
            'Unauthenticated.',
            statusCode: 401,
          );
          expect(await pay(), isA<PaymentUnauthorized>());
          expect((await pending.read(_userId))?.orderId, testOrderId);
        },
      );

      test('verify OK but not active yet -> polls status + current with '
          'bounded delays, then a calm PENDING; order kept', () async {
        remote.onCurrent = (_) => null;
        final result = await pay();
        expect(result, isA<PaymentPending>());
        expect(
          (result as PaymentPending).message,
          contains('confirming your payment'),
        );
        expect(remote.currentReads, 4, reason: '1 immediate + 3 polls');
        expect(remote.statusChecks, hasLength(3));
        expect(slept, RazorpayTestPaymentGateway.defaultConfirmDelays);
        expect(remote.verified, hasLength(1), reason: 'verify never repeated');
        expect((await pending.read(_userId))?.isAwaitingConfirmation, isTrue);
      });

      test(
        'verify OK, active on the 3rd check -> confirmed; polling stops',
        () async {
          var reads = 0;
          remote.onCurrent = (userId) =>
              ++reads >= 3 ? serverSubscription(userId: userId) : null;
          expect(await pay(), isA<PaymentConfirmed>());
          expect(remote.currentReads, 3);
          expect(slept, hasLength(2));
          expect(await pending.read(_userId), isNull);
        },
      );

      test('verify OK, then the status turns failed while polling -> failed, '
          'order cleared, nothing activated', () async {
        remote.onCurrent = (_) => null;
        remote.onPaymentStatus = (id) => paymentStatus(id, 'failed');
        expect(await pay(), isA<PaymentFailed>());
        expect(await pending.read(_userId), isNull);
      });

      test('a current-subscription error while polling is retried by the '
          'poll, never by repeating verify', () async {
        var reads = 0;
        remote.onCurrent = (userId) {
          reads++;
          if (reads == 1) throw const NetworkException('offline');
          return serverSubscription(userId: userId);
        };
        expect(await pay(), isA<PaymentConfirmed>());
        expect(remote.verified, hasLength(1));
      });

      test('current 401 while confirming -> unauthorized', () async {
        remote.onCurrent = (_) => throw const UnauthorizedException(
          'Unauthenticated.',
          statusCode: 401,
        );
        expect(await pay(), isA<PaymentUnauthorized>());
      });

      test(
        'a second pay() while one is in progress is refused (one order)',
        () async {
          final release = Completer<RazorpayCheckoutResult>();
          launcher.result = (_) => release.future;
          final first = pay();
          await Future<void>.delayed(Duration.zero);
          final second = await pay();
          expect(second, isA<PaymentFailed>());
          release.complete(const RazorpayCheckoutCancelled());
          expect(await first, isA<PaymentCancelled>());
          expect(remote.createdOrdersFor, hasLength(1));
        },
      );

      test('the verify request never carries an amount or a secret', () async {
        await pay();
        final body = remote.verified.single.toVerifyJson();
        expect(
          body.keys,
          unorderedEquals([
            'razorpay_payment_id',
            'razorpay_order_id',
            'razorpay_signature',
          ]),
        );
      });
    },
  );

  group('reusing a stored order (no needless extra orders)', () {
    test('cancel, then Retry: status checked, SAME order reopened with its '
        'prefill; no second create-order', () async {
      launcher.result = (_) => const RazorpayCheckoutCancelled();
      expect(await pay(), isA<PaymentCancelled>());
      launcher.result = null;

      expect(await pay(), isA<PaymentConfirmed>());
      expect(remote.createdOrdersFor, [1]);
      expect(remote.statusChecks.first, testOrderId);
      expect(launcher.opened, hasLength(2));
      expect(launcher.opened.last.order.orderId, testOrderId);
      expect(launcher.opened.last.prefillName, testCustomerName);
    });

    test(
      'after an app restart: stored order (key, amount, currency) is '
      'reopened if unpaid; prefill falls back to the signed-in account',
      () async {
        await pending.save(_userId, _stored());
        gateway = newGateway(); // a fresh process: nothing in memory
        expect(await pay(), isA<PaymentConfirmed>());
        expect(remote.createdOrdersFor, isEmpty);
        final opened = launcher.opened.single;
        expect(opened.order.orderId, testOrderId);
        expect(opened.order.keyId, testKeyId);
        expect(opened.order.amountPaise, 100);
        expect(opened.prefillName, 'Asha');
        expect(opened.prefillContact, '+919876543210');
      },
    );

    test('stored order already PAID -> no new order, no checkout; calm '
        'pending and the order is marked as awaiting', () async {
      await pending.save(_userId, _stored());
      remote.onPaymentStatus = (id) => paymentStatus(id, 'paid');
      expect(await pay(), isA<PaymentPending>());
      expect(remote.createdOrdersFor, isEmpty);
      expect(launcher.opened, isEmpty);
      expect((await pending.read(_userId))?.isAwaitingConfirmation, isTrue);
    });

    test(
      'stored order closed (failed) -> cleared, a new order is created',
      () async {
        await pending.save(_userId, _stored(orderId: 'order_OLD0000000001'));
        remote.onPaymentStatus = (id) => paymentStatus(id, 'failed');
        expect(await pay(), isA<PaymentConfirmed>());
        expect(remote.createdOrdersFor, [1]);
      },
    );

    test('stored order for ANOTHER plan, unpaid -> never reused for this '
        'plan; a new order is created', () async {
      await pending.save(_userId, _stored(orderId: 'order_OLD0000000001'));
      await pay(_family);
      expect(remote.createdOrdersFor, [2]);
      expect(launcher.opened.single.order.amountPaise, 19900);
    });

    test('server does not know the stored order (404) -> new order', () async {
      await pending.save(_userId, _stored(orderId: 'order_OLD0000000001'));
      remote.onPaymentStatus = (_) =>
          throw const ServerException('Not Found', statusCode: 404);
      await pay();
      expect(remote.createdOrdersFor, [1]);
    });

    test('status of the stored order cannot be checked (offline) -> failed; '
        'NO new order while its fate is unknown', () async {
      await pending.save(_userId, _stored());
      remote.onPaymentStatus = (_) => throw const NetworkException('offline');
      expect(await pay(), isA<PaymentFailed>());
      expect(remote.createdOrdersFor, isEmpty);
      expect(launcher.opened, isEmpty);
    });

    test('a submitted (paid-on-device) order still pending on the server '
        '-> never paid again', () async {
      await pending.save(
        _userId,
        _stored(stage: PendingPaymentStage.submitted),
      );
      expect(await pay(), isA<PaymentPending>());
      expect(remote.createdOrdersFor, isEmpty);
      expect(launcher.opened, isEmpty);
    });

    test('unrecognised status: blocks a new order for a while, then lets '
        'the user start again', () async {
      await pending.save(_userId, _stored());
      remote.onPaymentStatus = (id) => paymentStatus(id, 'processing_x');
      expect(await pay(), isA<PaymentPending>());
      expect(remote.createdOrdersFor, isEmpty);

      now = _now.add(
        RazorpayTestPaymentGateway.unknownStatusGrace +
            const Duration(minutes: 1),
      );
      remote.onPaymentStatus = (id) => id == testOrderId
          ? paymentStatus(id, 'processing_x')
          : paymentStatus(id);
      await pay();
      expect(remote.createdOrdersFor, [1]);
    });

    test('stored order status 401 -> unauthorized', () async {
      await pending.save(_userId, _stored());
      remote.onPaymentStatus = (_) => throw const UnauthorizedException(
        'Unauthenticated.',
        statusCode: 401,
      );
      expect(await pay(), isA<PaymentUnauthorized>());
      expect(remote.createdOrdersFor, isEmpty);
    });
  });

  group('RazorpaySubscriptionReconciler (app restarted mid-checkout)', () {
    late RazorpaySubscriptionReconciler reconciler;

    setUp(() async {
      reconciler = RazorpaySubscriptionReconciler(
        remote: remote,
        pendingStore: pending,
      );
      await pending.save(_userId, _stored());
    });

    test(
      'server active -> subscription from the server; order cleared',
      () async {
        remote.onPaymentStatus = (id) => paymentStatus(id, 'paid');
        final subscription = await reconciler.load(_userId);
        expect(remote.statusChecks, [testOrderId]);
        expect(subscription?.isActiveFor(_userId, _now), isTrue);
        expect(await pending.read(_userId), isNull);
      },
    );

    test(
      'paid on the server but not active yet -> kept, marked awaiting',
      () async {
        remote.onPaymentStatus = (id) => paymentStatus(id, 'paid');
        remote.onCurrent = (_) => null;
        expect(await reconciler.load(_userId), isNull);
        expect((await pending.read(_userId))?.isAwaitingConfirmation, isTrue);
      },
    );

    test('still pending -> kept for next time', () async {
      remote.onCurrent = (_) => null;
      expect(await reconciler.load(_userId), isNull);
      expect(await pending.read(_userId), isNotNull);
    });

    test('closed (failed) -> stop tracking', () async {
      remote.onPaymentStatus = (id) => paymentStatus(id, 'failed');
      remote.onCurrent = (_) => null;
      await reconciler.load(_userId);
      expect(await pending.read(_userId), isNull);
    });

    test(
      'server unreachable -> kept; current subscription error surfaces',
      () async {
        remote.onPaymentStatus = (_) => throw const NetworkException('offline');
        remote.onCurrent = (_) => throw const NetworkException('offline');
        await expectLater(
          reconciler.load(_userId),
          throwsA(isA<NetworkException>()),
        );
        expect(await pending.read(_userId), isNotNull);
      },
    );

    test('a 401 on the status check is rethrown (caller logs out)', () async {
      remote.onPaymentStatus = (_) => throw const UnauthorizedException(
        'Unauthenticated.',
        statusCode: 401,
      );
      await expectLater(
        reconciler.load(_userId),
        throwsA(isA<UnauthorizedException>()),
      );
    });

    test('server does not know the order (404) -> stop tracking', () async {
      remote.onPaymentStatus = (_) =>
          throw const ServerException('Not Found', statusCode: 404);
      remote.onCurrent = (_) => null;
      await reconciler.load(_userId);
      expect(await pending.read(_userId), isNull);
    });

    test('a newer pending order is never cleared by an older one', () async {
      await pending.save(_userId, _stored(orderId: 'order_NEWER00000001'));
      await pending.clear(_userId, orderId: testOrderId);
      expect((await pending.read(_userId))?.orderId, 'order_NEWER00000001');
    });

    test('the pending record holds only non-secret reopen data: no payment '
        'ID, signature, secret, name, mobile or email', () {
      final raw = store.values[PendingPaymentStore.keyFor(_userId)]!;
      final json = jsonDecode(raw) as Map;
      expect(
        json.keys,
        unorderedEquals([
          'order_id',
          'plan_id',
          'key_id',
          'amount',
          'currency',
          'created_at',
          'stage',
        ]),
      );
      for (final forbidden in [
        testPaymentId,
        testSignature,
        testCustomerName,
        testCustomerMobile,
        'secret',
        '@',
      ]) {
        expect(raw, isNot(contains(forbidden)));
      }
    });

    test('a record from an older build is dropped, not misread', () async {
      store.values[PendingPaymentStore.keyFor(_userId)] = jsonEncode({
        'order_id': testOrderId,
        'plan_key': 'trial',
        'created_at': _now.toIso8601String(),
      });
      expect(await pending.read(_userId), isNull);
      expect(store.values, isEmpty);
    });
  });

  group('providers & PlanPurchaseController in Razorpay test mode', () {
    late ProviderContainer container;

    ProviderContainer make({
      PaymentProvider provider = PaymentProvider.razorpay,
      List overrides = const [],
    }) {
      container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          subscriptionClockProvider.overrideWithValue(() => _now),
          authLocalStorageProvider.overrideWithValue(FakeAuthLocalStorage()),
          paymentProviderProvider.overrideWithValue(provider),
          subscriptionPaymentRemoteDataSourceProvider.overrideWithValue(remote),
          razorpayCheckoutLauncherProvider.overrideWithValue(launcher),
          razorpayConfirmSleepProvider.overrideWithValue((d) async {}),
          // Buying is admin-only; this account is a Safe Circle admin.
          planAdminOverride,
          ...overrides.cast(),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(authSessionProvider.notifier)
          .setAuthenticated(user: _user, isProfileComplete: true);
      return container;
    }

    test('Razorpay mode uses the Razorpay gateway — never the demo', () {
      make();
      final gateway = container.read(planPaymentGatewayProvider);
      expect(gateway, isA<RazorpayTestPaymentGateway>());
      expect(gateway, isNot(isA<LocalDemoPaymentGateway>()));
    });

    test('unavailable mode refuses purchases; nothing is opened', () async {
      make(provider: PaymentProvider.unavailable);
      final gateway = container.read(planPaymentGatewayProvider);
      expect(gateway, isA<UnavailablePaymentGateway>());
      expect(await gateway.pay(_trial, userId: _userId), isA<PaymentFailed>());
      expect(launcher.opened, isEmpty);
    });

    test(
      'status comes from the server; a device demo record is ignored',
      () async {
        make();
        // A leftover local-demo record for this account on the device.
        await LocalSubscriptionRepository(
          store,
        ).save(testSubscription(userId: _userId, confirmedAt: _now));
        remote.onCurrent = (_) => null;
        expect(await container.read(subscriptionStatusProvider.future), isNull);
        expect(remote.currentReads, 1);
      },
    );

    test(
      'server unreachable at launch -> no subscription (never active)',
      () async {
        make();
        remote.onCurrent = (_) => throw const NetworkException('offline');
        expect(await container.read(subscriptionStatusProvider.future), isNull);
      },
    );

    test('401 at launch -> no subscription and the session is cleared '
        '(router returns to Login)', () async {
      make();
      remote.onCurrent = (_) => throw const UnauthorizedException(
        'Unauthenticated.',
        statusCode: 401,
      );
      // Completes (never hangs Splash) …
      expect(await container.read(subscriptionStatusProvider.future), isNull);
      // … and the session is cleared right after.
      await pumpEventQueue();
      expect(container.read(authSessionProvider).user, isNull);
    });

    test('confirmed payment publishes the SERVER subscription and saves '
        'nothing on the device', () async {
      make();
      remote.onCurrent = (_) => null; // no plan before buying
      await container.read(subscriptionStatusProvider.future);
      remote.onCurrent = (userId) => serverSubscription(userId: userId);

      final outcome = await container
          .read(planPurchaseProvider.notifier)
          .purchase(apiTrialPlan);

      expect(outcome, PlanPurchaseOutcome.activated);
      final status = container.read(subscriptionStatusProvider).value!;
      expect(status.source, razorpayPaymentSource);
      expect(status.transactionId, testPaymentId);
      expect(
        store.values.containsKey(LocalSubscriptionRepository.keyFor(_userId)),
        isFalse,
      );
    });

    test('a Razorpay "confirmed" without the server subscription is never '
        'turned into a device-made one', () async {
      make(
        overrides: [
          planPaymentGatewayProvider.overrideWithValue(
            _FixedGateway(const PaymentConfirmed(transactionId: 'pay_X')),
          ),
        ],
      );
      remote.onCurrent = (_) => null;
      final outcome = await container
          .read(planPurchaseProvider.notifier)
          .purchase(apiTrialPlan);
      expect(outcome, PlanPurchaseOutcome.failed);
      expect(container.read(subscriptionStatusProvider).value, isNull);
      expect(store.values, isEmpty);
    });

    test('failure -> failed with message, no plan; Retry reuses the order '
        'and succeeds', () async {
      make();
      remote.onCurrent = (_) => null;
      launcher.result = (_) => const RazorpayCheckoutFailure();
      final controller = container.read(planPurchaseProvider.notifier);
      expect(
        await controller.purchase(apiTrialPlan),
        PlanPurchaseOutcome.failed,
      );
      expect(container.read(planPurchaseProvider).error, isNotNull);
      expect(container.read(planPurchaseProvider).isProcessing, isFalse);
      expect(container.read(subscriptionStatusProvider).value, isNull);

      // Retry succeeds — on the same order.
      launcher.result = null;
      remote.onCurrent = (userId) => serverSubscription(userId: userId);
      expect(
        await controller.purchase(apiTrialPlan),
        PlanPurchaseOutcome.activated,
      );
      expect(remote.createdOrdersFor, hasLength(1));
    });

    test('cancel -> cancelled notice, no error, no plan', () async {
      make();
      remote.onCurrent = (_) => null;
      launcher.result = (_) => const RazorpayCheckoutCancelled();
      expect(
        await container
            .read(planPurchaseProvider.notifier)
            .purchase(apiTrialPlan),
        PlanPurchaseOutcome.cancelled,
      );
      final state = container.read(planPurchaseProvider);
      expect(state.error, isNull);
      expect(state.notice, contains('cancelled'));
      expect(container.read(subscriptionStatusProvider).value, isNull);
      // Kept for reuse, but NOT "awaiting confirmation".
      final stored = await container.read(pendingPaymentOrderProvider.future);
      expect(stored?.isAwaitingConfirmation, isFalse);
    });

    test('pending -> isPending; checkStatus activates once the server says '
        'so (webhook reconciled)', () async {
      make();
      remote.onCurrent = (_) => null;
      remote.onVerify = (_) => throw const NetworkException('offline');
      final controller = container.read(planPurchaseProvider.notifier);
      expect(
        await controller.purchase(apiTrialPlan),
        PlanPurchaseOutcome.pending,
      );
      expect(container.read(planPurchaseProvider).isPending, isTrue);
      expect(
        (await container.read(
          pendingPaymentOrderProvider.future,
        ))?.isAwaitingConfirmation,
        isTrue,
      );

      // Still nothing on the server.
      expect(await controller.checkStatus(), PlanPurchaseOutcome.pending);

      // The backend activated it.
      remote.onPaymentStatus = (id) => paymentStatus(id, 'paid');
      remote.onCurrent = (userId) => serverSubscription(userId: userId);
      expect(await controller.checkStatus(), PlanPurchaseOutcome.activated);
      expect(await pending.read(_userId), isNull);
    });

    test('double tap: a second purchase while processing is ignored', () async {
      make();
      remote.onCurrent = (_) => null;
      final release = Completer<RazorpayCheckoutResult>();
      launcher.result = (_) => release.future;
      final controller = container.read(planPurchaseProvider.notifier);
      final first = controller.purchase(apiTrialPlan);
      await Future<void>.delayed(Duration.zero);
      expect(await controller.purchase(apiTrialPlan), PlanPurchaseOutcome.busy);
      release.complete(const RazorpayCheckoutCancelled());
      await first;
      expect(remote.createdOrdersFor, hasLength(1));
    });

    test('401 during purchase -> failed and the session is cleared', () async {
      make();
      remote.onCurrent = (_) => null;
      await container.read(subscriptionStatusProvider.future);
      remote.onCreateOrder = (_) => throw const UnauthorizedException(
        'Unauthenticated.',
        statusCode: 401,
      );
      expect(
        await container
            .read(planPurchaseProvider.notifier)
            .purchase(apiTrialPlan),
        PlanPurchaseOutcome.failed,
      );
      expect(container.read(authSessionProvider).user, isNull);
      expect(launcher.opened, isEmpty);
    });
  });

  test('default build (no flag): the demo gateway, no Razorpay', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(paymentProviderProvider), PaymentProvider.localDemo);
    expect(
      container.read(planPaymentGatewayProvider),
      isA<LocalDemoPaymentGateway>(),
    );
  });
}

class _FixedGateway implements PlanPaymentGateway {
  _FixedGateway(this.result);
  final PaymentResult result;

  @override
  String get source => razorpayPaymentSource;

  @override
  bool get isDemo => false;

  @override
  Future<PaymentResult> pay(CheckoutPlan plan, {required int userId}) async =>
      result;
}
