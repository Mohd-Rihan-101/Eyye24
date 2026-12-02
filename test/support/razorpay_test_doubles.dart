import 'dart:async';

import 'package:eyye24_app/features/subscription/data/razorpay_checkout_launcher.dart';
import 'package:eyye24_app/features/subscription/data/subscription_payment_remote_data_source.dart';
import 'package:eyye24_app/features/subscription/domain/payment_backend_contract.dart';
import 'package:eyye24_app/features/subscription/domain/plan_option.dart';
import 'package:eyye24_app/features/subscription/domain/razorpay_payment.dart';
import 'package:eyye24_app/features/subscription/domain/user_subscription.dart';

import 'subscription_test_doubles.dart';

/// Illustrative TEST-mode values only — not real Razorpay identifiers.
const testOrderId = 'order_TEST000000001';
const testKeyId = 'rzp_test_EXAMPLEKEY0001';
const testPaymentId = 'pay_TEST000000001';
const testSignature = 'test_signature_not_real';
const testCustomerName = 'Test Customer';
const testCustomerMobile = '+919999999999';

// ---------------------------------------------------------------------------
// Real response shapes (verified 2026-12-01; values illustrative)
// ---------------------------------------------------------------------------

/// `data` of `POST /create-order`, exactly as the backend sends it.
Map<String, dynamic> createOrderJson({
  String orderId = testOrderId,
  String key = testKeyId,
  int amount = 100,
  String currency = 'INR',
  String planName = 'Trial',
}) => {
  'payment_order_id': 41,
  'order_id': orderId,
  'razorpay_payment_id': null,
  'status': 'pending',
  'amount': amount,
  'currency': currency,
  'subscription_id': 77,
  'paid_at': null,
  'key': key,
  'plan_name': planName,
  'customer_name': testCustomerName,
  'customer_mobile': testCustomerMobile,
};

/// `data` of `GET /payments/{order_id}/status`.
Map<String, dynamic> paymentStatusJson({
  String orderId = testOrderId,
  String status = 'pending',
}) => {
  'payment_order_id': 41,
  'order_id': orderId,
  'razorpay_payment_id': null,
  'status': status,
  'amount': 100,
  'currency': 'INR',
  'subscription_id': 77,
  'paid_at': null,
};

/// `data` of `GET /subscriptions/current` with nothing active (verified).
const Map<String, dynamic> inactiveCurrentJson = {
  'is_active': false,
  'subscription': null,
};

/// `data` of `GET /subscriptions/current` when active. The `subscription`
/// object's real shape is NOT known yet: this one is illustrative and uses
/// the keys listed (as assumptions) in payment_backend_contract.dart.
Map<String, dynamic> activeCurrentJson({Map<String, dynamic>? subscription}) =>
    {
      'is_active': true,
      'subscription':
          subscription ??
          {
            'plan_id': 1,
            'plan_name': 'Trial',
            'starts_at': '2026-11-16T10:00:00Z',
            'ends_at': '2026-12-01T10:00:00Z',
          },
    };

RazorpayOrder testOrder({
  String orderId = testOrderId,
  String keyId = testKeyId,
  int amountPaise = 100,
  String currency = 'INR',
}) => RazorpayOrder.fromData(
  createOrderJson(
    orderId: orderId,
    key: keyId,
    amount: amountPaise,
    currency: currency,
  ),
);

PaymentOrderStatus paymentStatus(String orderId, [String status = 'pending']) =>
    PaymentOrderStatus.fromData(
      paymentStatusJson(orderId: orderId, status: status),
    );

/// The server-reported ACTIVE subscription for [userId].
UserSubscription serverSubscription({required int userId}) =>
    parseCurrentSubscription(activeCurrentJson(), userId: userId)!;

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

/// Scripted backend. Each field decides the next answer; every call is
/// recorded so tests can assert what was (not) sent.
class FakeSubscriptionPaymentRemote
    implements SubscriptionPaymentRemoteDataSource {
  FutureOr<List<PlanOption>> Function() onPlans = () => [
    apiTrialPlan,
    apiFamilyPlan,
  ];
  FutureOr<RazorpayOrder> Function(int planId) onCreateOrder = (planId) =>
      testOrder(amountPaise: planId == apiFamilyPlan.id ? 19900 : 100);

  /// Completes = the backend accepted the submission (any 2xx).
  FutureOr<void> Function(RazorpayCheckoutSuccess payment) onVerify = (_) {};
  FutureOr<PaymentOrderStatus> Function(String orderId) onPaymentStatus =
      (id) => paymentStatus(id);
  FutureOr<UserSubscription?> Function(int userId) onCurrent = (userId) =>
      serverSubscription(userId: userId);

  int planReads = 0;
  final List<int> createdOrdersFor = [];
  final List<RazorpayCheckoutSuccess> verified = [];
  final List<String> statusChecks = [];
  int currentReads = 0;

  @override
  Future<List<PlanOption>> fetchPlans() async {
    planReads++;
    return onPlans();
  }

  @override
  Future<RazorpayOrder> createOrder({required int planId}) async {
    createdOrdersFor.add(planId);
    return onCreateOrder(planId);
  }

  @override
  Future<void> verifyPayment(RazorpayCheckoutSuccess payment) async {
    verified.add(payment);
    await onVerify(payment);
  }

  @override
  Future<PaymentOrderStatus> fetchPaymentStatus(String orderId) async {
    statusChecks.add(orderId);
    return onPaymentStatus(orderId);
  }

  @override
  Future<UserSubscription?> fetchCurrentSubscription({
    required int userId,
  }) async {
    currentReads++;
    return onCurrent(userId);
  }
}

/// Records every checkout it was asked to open and answers with [result].
class FakeCheckoutLauncher implements RazorpayCheckoutLauncher {
  FakeCheckoutLauncher([this.result]);

  FutureOr<RazorpayCheckoutResult> Function(RazorpayCheckoutRequest)? result;
  final List<RazorpayCheckoutRequest> opened = [];

  @override
  Future<RazorpayCheckoutResult> open(RazorpayCheckoutRequest request) async {
    opened.add(request);
    final answer = result;
    if (answer != null) return answer(request);
    return RazorpayCheckoutSuccess(
      paymentId: testPaymentId,
      orderId: request.order.orderId,
      signature: testSignature,
    );
  }
}

/// Stands in for the `razorpay_flutter` plugin: tests fire its events.
class FakeRazorpaySdk implements RazorpaySdk {
  final Map<String, List<Function>> handlers = {};
  final List<Map<String, dynamic>> openedWith = [];
  int clearCount = 0;

  /// Runs inside `open` — e.g. to fire an event or throw asynchronously.
  void Function(FakeRazorpaySdk sdk)? onOpen;

  @override
  void on(String event, Function handler) =>
      (handlers[event] ??= []).add(handler);

  @override
  void open(Map<String, dynamic> options) {
    openedWith.add(options);
    onOpen?.call(this);
  }

  @override
  void clear() {
    clearCount++;
    handlers.clear();
  }

  void emit(String event, Object? payload) {
    for (final handler in List.of(handlers[event] ?? const <Function>[])) {
      Function.apply(handler, [payload]);
    }
  }
}
