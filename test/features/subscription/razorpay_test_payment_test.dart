import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/features/subscription/data/pending_payment_store.dart';
import 'package:eyye24_app/features/subscription/data/razorpay_checkout_launcher.dart';
import 'package:eyye24_app/features/subscription/data/razorpay_test_payment_gateway.dart';
import 'package:eyye24_app/features/subscription/data/subscription_payment_remote_data_source.dart';
import 'package:eyye24_app/features/subscription/domain/payment.dart';
import 'package:eyye24_app/features/subscription/domain/payment_backend_contract.dart';
import 'package:eyye24_app/features/subscription/domain/payment_provider.dart';
import 'package:eyye24_app/features/subscription/domain/plan_checkout.dart';
import 'package:eyye24_app/features/subscription/domain/plan_option.dart';
import 'package:eyye24_app/features/subscription/domain/razorpay_payment.dart';
import 'package:eyye24_app/features/subscription/domain/user_subscription.dart';

import '../../support/demo_test_doubles.dart';
import '../../support/subscription_test_doubles.dart';

const _userId = 7;
final _now = DateTime.utc(2026, 11, 28, 10);

/// Backend plan ids 1 and 2, as `GET /plans` returns them.
final _trial = apiTrialPlan.checkoutPlan;
final _family = apiFamilyPlan.checkoutPlan;

RazorpayOrder _orderFor(
  CheckoutPlan plan, {
  String key = 'rzp_test_abc',
  String? customerName = 'Asha',
  String? customerMobile = '+91999',
}) => RazorpayOrder(
  orderId: 'order_plan${plan.planId}',
  keyId: key,
  amountPaise: plan.amountPaise,
  currency: 'INR',
  customerName: customerName,
  customerMobile: customerMobile,
);

/// `GET /subscriptions/current` with `is_active: true`.
UserSubscription _serverSub(CheckoutPlan plan) => parseCurrentSubscription({
  'is_active': true,
  'subscription': {
    'plan_id': plan.planId,
    'plan_name': plan.name,
    'total_users': plan.totalUsers,
    'razorpay_payment_id': 'pay_SERVER1',
    'starts_at': '2026-11-28T10:00:00Z',
    'ends_at': '2026-12-13T10:00:00Z',
  },
}, userId: _userId)!;

/// Simple settable backend fake (also used by
/// razorpay_purchase_controller_test.dart).
class FakeRemote implements SubscriptionPaymentRemoteDataSource {
  List<PlanOption> plans = apiPlans;
  RazorpayOrder Function(int planId)? order;
  Object? orderError;
  Object? verifyError;
  UserSubscription? current;
  Object? currentError;
  PaymentOrderStatus Function(String orderId)? orderStatus;
  Object? orderStatusError;

  final List<int> createdFor = [];
  final List<RazorpayCheckoutSuccess> verified = [];

  @override
  Future<List<PlanOption>> fetchPlans() async => plans;

  @override
  Future<RazorpayOrder> createOrder({required int planId}) async {
    createdFor.add(planId);
    if (orderError != null) throw orderError!;
    return order!(planId);
  }

  @override
  Future<void> verifyPayment(RazorpayCheckoutSuccess payment) async {
    verified.add(payment);
    if (verifyError != null) throw verifyError!;
  }

  @override
  Future<UserSubscription?> fetchCurrentSubscription({
    required int userId,
  }) async {
    if (currentError != null) throw currentError!;
    return current;
  }

  @override
  Future<PaymentOrderStatus> fetchPaymentStatus(String orderId) async {
    if (orderStatusError != null) throw orderStatusError!;
    return orderStatus?.call(orderId) ??
        PaymentOrderStatus(
          orderId: orderId,
          rawStatus: 'pending',
          state: PaymentOrderState.unpaid,
        );
  }
}

class FakeLauncher implements RazorpayCheckoutLauncher {
  FakeLauncher(this.result);
  RazorpayCheckoutResult result;
  final List<RazorpayCheckoutRequest> opened = [];

  /// The pending order as stored at the moment checkout opened.
  PendingPaymentOrder? pendingAtOpen;
  PendingPaymentStore? store;

  @override
  Future<RazorpayCheckoutResult> open(RazorpayCheckoutRequest request) async {
    opened.add(request);
    pendingAtOpen = await store?.read(_userId);
    return result;
  }
}

RazorpayCheckoutSuccess _successFor(CheckoutPlan plan) =>
    RazorpayCheckoutSuccess(
      paymentId: 'pay_1',
      orderId: 'order_plan${plan.planId}',
      signature: 'sig_1',
    );

PaymentOrderStatus _status(String id, String status) =>
    PaymentOrderStatus.fromData({'order_id': id, 'status': status});

late FakeRemote remote;
late FakeLauncher launcher;
late PendingPaymentStore pending;

RazorpayTestPaymentGateway _gateway({
  CheckoutPrefill fallback = (name: null, contact: null),
}) => RazorpayTestPaymentGateway(
  remote: remote,
  launcher: launcher,
  pendingStore: pending,
  clock: () => _now,
  fallbackPrefill: () => fallback,
  sleep: (_) async {},
);

void main() {
  setUp(() {
    remote = FakeRemote()
      ..order = (id) => _orderFor(id == _trial.planId ? _trial : _family);
    pending = PendingPaymentStore(FakeLocalStore());
    launcher = FakeLauncher(const RazorpayCheckoutCancelled())..store = pending;
  });

  group('order creation', () {
    test('Trial: backend order, ₹1 = 100 paise INR, test key', () async {
      launcher.result = _successFor(_trial);
      remote.current = _serverSub(_trial);
      final result = await _gateway().pay(_trial, userId: _userId);

      expect(remote.createdFor, [1]);
      final options = launcher.opened.single.toOptions();
      expect(options['amount'], 100);
      expect(options['currency'], 'INR');
      expect(options['order_id'], 'order_plan1');
      expect((options['key'] as String).startsWith('rzp_test_'), isTrue);
      expect(result, isA<PaymentConfirmed>());
    });

    test('Family: ₹199 = 19900 paise', () async {
      launcher.result = _successFor(_family);
      remote.current = _serverSub(_family);
      final result = await _gateway().pay(_family, userId: _userId);

      expect(remote.createdFor, [2]);
      expect(launcher.opened.single.toOptions()['amount'], 19900);
      final sub = (result as PaymentConfirmed).subscription!;
      expect(sub.totalUsers, 2);
      expect(sub.transactionId, 'pay_SERVER1');
      expect(sub.expiresAt, DateTime.utc(2026, 12, 13, 10));
    });

    test('pending order is saved BEFORE checkout opens; kept after a '
        'cancel so Retry can reuse it', () async {
      await _gateway().pay(_trial, userId: _userId);
      expect(launcher.pendingAtOpen?.orderId, 'order_plan1');
      expect((await pending.read(_userId))?.orderId, 'order_plan1');
    });

    test('create-order sends the plan\'s API id — never a hardcoded or '
        'configured one', () async {
      await _gateway().pay(_family, userId: _userId);
      expect(remote.createdFor, [_family.planId]);
    });

    test('order API failure (404) -> failed, no checkout', () async {
      remote.orderError = const ServerException('Not found', statusCode: 404);
      final result = await _gateway().pay(_trial, userId: _userId);
      expect(
        (result as PaymentFailed).message,
        contains('No payment was taken'),
      );
      expect(launcher.opened, isEmpty);
      expect(await pending.read(_userId), isNull);
    });

    test('network failure creating order -> failed, no checkout', () async {
      remote.orderError = const NetworkException('offline');
      expect(
        await _gateway().pay(_trial, userId: _userId),
        isA<PaymentFailed>(),
      );
      expect(launcher.opened, isEmpty);
    });

    test('LIVE key from the server is refused; checkout never opens', () async {
      remote.order = (_) => _orderFor(_trial, key: 'rzp_live_xyz');
      final result = await _gateway().pay(_trial, userId: _userId);
      // CHANGED 2026-12-08: wording only (was 'No payment was started').
      expect((result as PaymentFailed).message, paymentsUnavailableMessage);
      expect(launcher.opened, isEmpty);
    });

    test(
      'server price differs from shown price -> stop, no checkout',
      () async {
        remote.order = (_) => const RazorpayOrder(
          orderId: 'order_x',
          keyId: 'rzp_test_abc',
          amountPaise: 500,
          currency: 'INR',
        );
        final result = await _gateway().pay(_trial, userId: _userId);
        expect((result as PaymentFailed).message, contains('price'));
        expect(launcher.opened, isEmpty);
      },
    );

    test('prefill only uses what is known (create-order first, then the '
        'account); blanks are dropped', () async {
      remote.order = (_) => _orderFor(_trial, customerMobile: null);
      await _gateway(
        fallback: (name: 'Other', contact: '  '),
      ).pay(_trial, userId: _userId);
      final options = launcher.opened.single.toOptions();
      expect(options['prefill'], {'name': 'Asha'});
      // No payment-method restriction: Razorpay shows its own methods.
      expect(options.containsKey('method'), isFalse);
    });
  });

  group('checkout outcomes', () {
    test('failure callback -> failed, nothing verified, order kept for '
        'reconciliation', () async {
      launcher.result = const RazorpayCheckoutFailure(description: 'Declined');
      final result = await _gateway().pay(_trial, userId: _userId);
      // CHANGED 2026-12-08: was contains('Declined'). The fixed app text
      // is shown, never Razorpay's own description.
      expect((result as PaymentFailed).message, paymentFailedMessage);
      expect(result.message, isNot(contains('Declined')));
      expect(remote.verified, isEmpty);
      expect((await pending.read(_userId))?.orderId, 'order_plan1');
    });

    test('cancel -> cancelled, nothing verified', () async {
      expect(
        await _gateway().pay(_trial, userId: _userId),
        isA<PaymentCancelled>(),
      );
      expect(remote.verified, isEmpty);
    });

    test('external wallet -> failed (not paid)', () async {
      launcher.result = const RazorpayCheckoutExternalWallet('paytm');
      expect(
        await _gateway().pay(_trial, userId: _userId),
        isA<PaymentFailed>(),
      );
      expect(remote.verified, isEmpty);
    });

    test('success callback alone never confirms: backend verifies', () async {
      launcher.result = _successFor(_trial);
      remote.current = _serverSub(_trial);
      await _gateway().pay(_trial, userId: _userId);
      expect(remote.verified.single.toVerifyJson(), {
        'razorpay_order_id': 'order_plan1',
        'razorpay_payment_id': 'pay_1',
        'razorpay_signature': 'sig_1',
      });
      expect(await pending.read(_userId), isNull);
    });

    test('backend signature rejection (400) -> failed, order kept', () async {
      launcher.result = _successFor(_trial);
      remote.verifyError = const ServerException('Bad sig', statusCode: 400);
      final result = await _gateway().pay(_trial, userId: _userId);
      expect(result, isA<PaymentFailed>());
      expect((await pending.read(_userId))?.orderId, 'order_plan1');
    });

    test('verify 2xx with success:false -> failed, never confirmed', () async {
      launcher.result = _successFor(_trial);
      remote.verifyError = const ServerException('No', statusCode: 200);
      remote.current = _serverSub(_trial); // must not be used
      expect(
        await _gateway().pay(_trial, userId: _userId),
        isA<PaymentFailed>(),
      );
    });

    test(
      'verify unreachable -> pending, order kept for reconciliation',
      () async {
        launcher.result = _successFor(_trial);
        remote.verifyError = const RequestTimeoutException('timeout');
        expect(
          await _gateway().pay(_trial, userId: _userId),
          isA<PaymentPending>(),
        );
        expect((await pending.read(_userId))?.orderId, 'order_plan1');
      },
    );

    test(
      'verified but is_active still false after polling -> pending',
      () async {
        launcher.result = _successFor(_trial);
        remote.current = null;
        expect(
          await _gateway().pay(_trial, userId: _userId),
          isA<PaymentPending>(),
        );
        // A non-active answer never confirms, even with a subscription body.
        remote.current = parseCurrentSubscription({
          'is_active': false,
          'subscription': {'plan_name': 'Trial'},
        }, userId: _userId);
        expect(
          await _gateway().pay(_trial, userId: _userId),
          isA<PaymentPending>(),
        );
      },
    );

    test('concurrent pay() is refused (duplicate submission)', () async {
      final gateway = _gateway();
      final first = gateway.pay(_trial, userId: _userId);
      final second = await gateway.pay(_trial, userId: _userId);
      expect(second, isA<PaymentFailed>());
      await first;
      expect(remote.createdFor, [1]);
    });
  });

  group('reconciliation (app restarted mid-checkout)', () {
    late RazorpaySubscriptionReconciler reconciler;
    setUp(() async {
      reconciler = RazorpaySubscriptionReconciler(
        remote: remote,
        pendingStore: pending,
      );
      await pending.save(
        _userId,
        PendingPaymentOrder(
          orderId: 'order_plan1',
          planId: 1,
          keyId: 'rzp_test_abc',
          amountPaise: 100,
          currency: 'INR',
          createdAt: _now,
        ),
      );
    });

    test(
      'paid on server -> pending cleared, subscription from server',
      () async {
        remote.orderStatus = (id) => _status(id, 'paid');
        remote.current = _serverSub(_trial);
        final sub = await reconciler.load(_userId);
        expect(sub?.isActiveFor(_userId, _now), isTrue);
        expect(await pending.read(_userId), isNull);
      },
    );

    test('still attempted (assumed unpaid value) -> kept', () async {
      remote.orderStatus = (id) => _status(id, 'attempted');
      await reconciler.load(_userId);
      expect(await pending.read(_userId), isNotNull);
    });

    test('server unreachable -> kept for next time', () async {
      remote.orderStatusError = const NetworkException('offline');
      expect(await reconciler.reconcilePendingOrder(_userId), isNotNull);
      expect(await pending.read(_userId), isNotNull);
    });

    test('order unknown to server (404) -> cleared', () async {
      remote.orderStatusError = const ServerException('nf', statusCode: 404);
      expect(await reconciler.reconcilePendingOrder(_userId), isNull);
      expect(await pending.read(_userId), isNull);
    });

    test('a newer order is not cleared by an older one', () async {
      await pending.clear(_userId, orderId: 'order_OTHER');
      expect(await pending.read(_userId), isNotNull);
    });
  });

  group('models', () {
    test('RazorpayOrder.fromData rejects missing / fractional values', () {
      expect(
        () => RazorpayOrder.fromData({'key': 'rzp_test_a', 'amount': 100}),
        throwsFormatException,
      );
      expect(
        () => RazorpayOrder.fromData({
          'order_id': 'order_1',
          'key': 'rzp_test_a',
          'amount': 100.5,
          'currency': 'INR',
        }),
        throwsFormatException,
      );
    });

    test('validateRazorpayOrder: non-INR and non-order_ IDs refused', () {
      expect(
        validateRazorpayOrder(
          const RazorpayOrder(
            orderId: 'order_1',
            keyId: 'rzp_test_a',
            amountPaise: 100,
            currency: 'USD',
          ),
          expectedAmountPaise: 100,
        ),
        isNotNull,
      );
      expect(
        validateRazorpayOrder(
          const RazorpayOrder(
            orderId: 'fake',
            keyId: 'rzp_test_a',
            amountPaise: 100,
            currency: 'INR',
          ),
          expectedAmountPaise: 100,
        ),
        isNotNull,
      );
    });

    test('server subscription: only is_active:true counts as active', () {
      expect(
        parseCurrentSubscription({
          'is_active': false,
          'subscription': {'status': 'active'},
        }, userId: _userId),
        isNull,
      );
      final sub = _serverSub(_trial);
      expect(sub.isActiveFor(_userId, _now), isTrue);
      expect(sub.isRazorpay, isTrue);
    });
  });

  group('resolvePaymentProvider', () {
    test('default build -> local demo', () {
      expect(
        resolvePaymentProvider(
          razorpayTestRequested: false,
          isProduction: false,
          isSupportedPlatform: true,
        ),
        PaymentProvider.localDemo,
      );
    });
    test('requested on Android/iOS, non-production -> Razorpay test', () {
      expect(
        resolvePaymentProvider(
          razorpayTestRequested: true,
          isProduction: false,
          isSupportedPlatform: true,
        ),
        PaymentProvider.razorpay,
      );
    });
    // CHANGED 2026-12-05 (live payments): production -> Razorpay, never
    // the demo. Which keys it may use is tested in razorpay_live_mode_test.
    test('requested in production -> Razorpay (never demo)', () {
      final provider = resolvePaymentProvider(
        razorpayTestRequested: true,
        isProduction: true,
        isSupportedPlatform: true,
      );
      expect(provider, PaymentProvider.razorpay);
      expect(provider, isNot(PaymentProvider.localDemo));
    });
    test('requested on unsupported platform -> unavailable', () {
      expect(
        resolvePaymentProvider(
          razorpayTestRequested: true,
          isProduction: false,
          isSupportedPlatform: false,
        ),
        PaymentProvider.unavailable,
      );
    });
  });

  group('SubscriptionPaymentRemoteDataSourceImpl', () {
    late _CannedInterceptor canned;
    late SubscriptionPaymentRemoteDataSourceImpl source;
    setUp(() {
      canned = _CannedInterceptor();
      source = SubscriptionPaymentRemoteDataSourceImpl(
        ApiClient(interceptors: [canned]),
      );
    });

    test('createOrder sends ONLY plan_id (never an amount)', () async {
      canned.body = {
        'success': true,
        'data': {
          'order_id': 'order_1',
          'key': 'rzp_test_a',
          'amount': 100,
          'currency': 'INR',
        },
      };
      final order = await source.createOrder(planId: 1);
      expect(canned.last!.method, 'POST');
      expect(canned.last!.path, endsWith('/create-order'));
      expect(canned.last!.data, {'plan_id': 1});
      expect(order.amountPaise, 100);
    });

    test('success: false -> ServerException with backend message', () async {
      canned.body = {'success': false, 'message': 'Plan not found'};
      await expectLater(
        source.createOrder(planId: 1),
        throwsA(
          isA<ServerException>().having(
            (e) => e.message,
            'm',
            'Plan not found',
          ),
        ),
      );
    });

    test('malformed body -> ServerException, never a guessed value', () async {
      canned.body = {
        'success': true,
        'data': {'order_id': 'order_1'},
      };
      await expectLater(
        source.createOrder(planId: 1),
        throwsA(isA<ServerException>()),
      );
    });

    test('verifyPayment posts the three Razorpay values', () async {
      canned.body = {'success': true};
      await source.verifyPayment(_successFor(_trial));
      expect(canned.last!.path, endsWith('/verify-payment'));
      expect((canned.last!.data as Map).keys, {
        'razorpay_payment_id',
        'razorpay_order_id',
        'razorpay_signature',
      });
    });

    test('current subscription inactive -> null', () async {
      canned.body = {
        'success': true,
        'data': {'is_active': false, 'subscription': null},
      };
      expect(await source.fetchCurrentSubscription(userId: _userId), isNull);
      expect(canned.last!.path, endsWith('/subscriptions/current'));
    });
  });
}

/// Answers every request with [body] (HTTP 200) and remembers the request.
class _CannedInterceptor extends Interceptor {
  Object? body;
  RequestOptions? last;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    last = options;
    handler.resolve(
      Response<dynamic>(requestOptions: options, statusCode: 200, data: body),
    );
  }
}
