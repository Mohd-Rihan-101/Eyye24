import '../../../core/error/exceptions.dart';
import '../domain/payment.dart';
import '../domain/payment_backend_contract.dart';
import '../domain/plan_checkout.dart';
import '../domain/razorpay_payment.dart';
import '../domain/user_subscription.dart';
import 'pending_payment_store.dart';
import 'razorpay_checkout_launcher.dart';
import 'subscription_payment_remote_data_source.dart';

/// Contact details to prefill in checkout when the order itself has none
/// (an order reopened after an app restart: customer details are never
/// stored). Only what the signed-in account has; nothing is invented.
typedef CheckoutPrefill = ({String? name, String? contact});

/// Shown whenever the outcome is in the backend's hands.
const String paymentConfirmingMessage =
    'We’re confirming your payment with the server. This can take a '
    'minute — please don’t pay again. You can check the status below.';

/// Shown when Razorpay Checkout reports a failed payment.
const String paymentFailedMessage =
    'The payment didn’t go through. Your plan was not activated — you can '
    'try again.';

/// Razorpay Standard Checkout with the key the backend returns (test or
/// live — the class name is historical).
///
///  1. ORDER. If this account has a stored pending order for the same plan,
///     `GET /payments/{order_id}/status` is asked first; while it is unpaid
///     the SAME order is reopened (no extra backend order). Otherwise
///     `POST /create-order {plan_id}` — the backend prices the plan. A 409
///     ("An active subscription already exists.") is
///     [PaymentAlreadyActive], not an error.
///  2. The order is checked ([validateRazorpayOrder]): a key prefix this
///     build does not allow (live keys outside production, any unknown
///     prefix anywhere), a wrong currency or a price different from the
///     one shown stops here, before any checkout opens.
///  3. The order is saved as pending, THEN checkout opens.
///  4. Success callback -> `POST /verify-payment` (the app never checks
///     the signature). A 2xx means "submitted", nothing more.
///  5. `GET /subscriptions/current` decides: only `is_active: true` is a
///     [PaymentConfirmed]. If it is not active yet it is polled a few times
///     (with the order status in between); then [PaymentPending] and the
///     order stays saved for [RazorpaySubscriptionReconciler].
///
/// Cancel / failure / external wallet -> nothing activated; the pending
/// order is KEPT, so Retry can reuse it and a payment captured after a
/// reported failure (UPI) is still reconciled. create-order and
/// verify-payment are never retried automatically.
class RazorpayTestPaymentGateway implements PlanPaymentGateway {
  RazorpayTestPaymentGateway({
    required this._remote,
    required this._launcher,
    required this._pendingStore,
    required this._clock,
    required this._fallbackPrefill,
    Future<void> Function(Duration delay)? sleep,
    this._confirmDelays = defaultConfirmDelays,
    this._allowedKeyPrefixes = const [razorpayTestKeyPrefix],
  }) : _sleep = sleep ?? Future<void>.delayed;

  /// Waits between the `GET /subscriptions/current` checks after a
  /// verified payment: 1 immediate check + one after each delay (~10 s).
  static const defaultConfirmDelays = [
    Duration(seconds: 2),
    Duration(seconds: 3),
    Duration(seconds: 5),
  ];

  /// A stored, not-yet-submitted order whose server status this app
  /// doesn't recognise is not reused, and blocks a new order only for this
  /// long (a late UPI capture would normally be reported well within it).
  static const unknownStatusGrace = Duration(hours: 1);

  final SubscriptionPaymentRemoteDataSource _remote;
  final RazorpayCheckoutLauncher _launcher;
  final PendingPaymentStore _pendingStore;
  final DateTime Function() _clock;
  final CheckoutPrefill Function() _fallbackPrefill;
  final Future<void> Function(Duration delay) _sleep;
  final List<Duration> _confirmDelays;

  /// Key prefixes this build accepts from create-order (default: test
  /// only; production: live only — see `allowedRazorpayKeyPrefixes`).
  final List<String> _allowedKeyPrefixes;

  /// Orders created in this app session, with their prefill details, so a
  /// reopened order keeps them. Memory only — never stored.
  final Map<String, RazorpayOrder> _sessionOrders = {};

  bool _inProgress = false;

  @override
  String get source => razorpayPaymentSource;

  @override
  bool get isDemo => false;

  @override
  Future<PaymentResult> pay(CheckoutPlan plan, {required int userId}) async {
    // Second line of defence after PlanPurchaseController's own guard.
    if (_inProgress) {
      return const PaymentFailed('A payment is already in progress.');
    }
    _inProgress = true;
    try {
      return await _pay(plan, userId);
    } finally {
      _inProgress = false;
    }
  }

  Future<PaymentResult> _pay(CheckoutPlan plan, int userId) async {
    final obtained = await _obtainOrder(plan, userId);
    final RazorpayOrder order;
    switch (obtained) {
      case _Stop(:final result):
        return result;
      case _Ready(order: final ready):
        order = ready;
    }

    final fallback = _fallbackPrefill();
    final RazorpayCheckoutResult checkout;
    try {
      checkout = await _launcher.open(
        RazorpayCheckoutRequest(
          order: order,
          planName: plan.name,
          prefillName: order.customerName ?? fallback.name,
          prefillContact: order.customerMobile ?? fallback.contact,
        ),
      );
    } catch (_) {
      return const PaymentFailed(
        'Razorpay Checkout could not be opened. No payment was taken.',
      );
    }

    // On cancel, failure and external wallet the pending order is kept:
    // Retry reopens it while it is unpaid, and a payment captured later
    // (UPI after a reported failure) is still picked up by reconciliation.
    switch (checkout) {
      case RazorpayCheckoutCancelled():
        return const PaymentCancelled();
      case RazorpayCheckoutFailure():
        // A fixed text: Razorpay's own description (bank/gateway wording)
        // is never shown.
        return const PaymentFailed(paymentFailedMessage);
      case RazorpayCheckoutExternalWallet(:final walletName):
        return PaymentFailed(
          '${walletName ?? 'That wallet'} can’t be used for this payment. '
          'Please choose another payment method.',
        );
      case RazorpayCheckoutSuccess():
        await _pendingStore.markSubmitted(userId, orderId: order.orderId);
        return _verifyAndConfirm(
          checkout,
          plan,
          userId,
          isTestKey: order.isTestKey,
        );
    }
  }

  // ---------------------------------------------------------------------------
  // 1. Obtaining an order (reuse before create)
  // ---------------------------------------------------------------------------

  Future<_Obtained> _obtainOrder(CheckoutPlan plan, int userId) async {
    final pending = await _pendingStore.read(userId);
    if (pending != null) {
      final reuse = await _checkPending(pending, plan, userId);
      if (reuse != null) return reuse;
    }
    return _createOrder(plan, userId);
  }

  /// Decides what a stored order means for this purchase: a [_Ready] to
  /// reopen it, a [_Stop], or null to create a new order (the stored one
  /// has been cleared).
  Future<_Obtained?> _checkPending(
    PendingPaymentOrder pending,
    CheckoutPlan plan,
    int userId,
  ) async {
    final PaymentOrderStatus status;
    try {
      status = await _remote.fetchPaymentStatus(pending.orderId);
    } on UnauthorizedException catch (e) {
      if (e.statusCode == 401) return const _Stop(PaymentUnauthorized());
      return const _Stop(PaymentFailed(_genericStartError));
    } on ServerException catch (e) {
      if (e.statusCode == 404) {
        // The backend has no such order for this account.
        await _clear(userId, pending.orderId);
        return null;
      }
      return const _Stop(PaymentFailed(_previousCheckFailed));
    } on AppException {
      // Never create a second order while the first one's fate is unknown.
      return const _Stop(PaymentFailed(_previousCheckFailed));
    }

    switch (status.state) {
      case PaymentOrderState.paid:
        await _pendingStore.markSubmitted(userId, orderId: pending.orderId);
        return const _Stop(PaymentPending(paymentConfirmingMessage));
      case PaymentOrderState.closed:
        await _clear(userId, pending.orderId);
        return null;
      case PaymentOrderState.unpaid:
        if (pending.isAwaitingConfirmation) {
          // Razorpay reported success for it; the backend must settle it.
          return const _Stop(PaymentPending(paymentConfirmingMessage));
        }
        if (pending.planId != plan.planId) {
          // Another plan: start a fresh order for this one.
          await _clear(userId, pending.orderId);
          return null;
        }
        final order = _sessionOrders[pending.orderId] ?? pending.toOrder();
        if (validateRazorpayOrder(
              order,
              expectedAmountPaise: plan.amountPaise,
              allowedKeyPrefixes: _allowedKeyPrefixes,
            ) !=
            null) {
          await _clear(userId, pending.orderId);
          return null;
        }
        return _Ready(order);
      case PaymentOrderState.unknown:
        final age = _clock().toUtc().difference(pending.createdAt);
        if (pending.isAwaitingConfirmation || age < unknownStatusGrace) {
          return const _Stop(PaymentPending(paymentConfirmingMessage));
        }
        await _clear(userId, pending.orderId);
        return null;
    }
  }

  Future<_Obtained> _createOrder(CheckoutPlan plan, int userId) async {
    final RazorpayOrder order;
    try {
      order = await _remote.createOrder(planId: plan.planId);
    } on UnauthorizedException catch (e) {
      if (e.statusCode == 401) return const _Stop(PaymentUnauthorized());
      return const _Stop(PaymentFailed(_genericStartError));
    } on ServerException catch (e) {
      // 409 "An active subscription already exists." (verified): no order
      // was created and none is retried — the caller re-reads the
      // subscription instead of showing an error.
      if (e.statusCode == 409) return const _Stop(PaymentAlreadyActive());
      return _Stop(PaymentFailed(_createOrderErrorMessage(e)));
    } on AppException catch (e) {
      return _Stop(PaymentFailed(_createOrderErrorMessage(e)));
    }

    final invalid = validateRazorpayOrder(
      order,
      expectedAmountPaise: plan.amountPaise,
      allowedKeyPrefixes: _allowedKeyPrefixes,
    );
    if (invalid != null) return _Stop(PaymentFailed(invalid));

    _sessionOrders[order.orderId] = order;
    await _pendingStore.save(
      userId,
      PendingPaymentOrder.fromOrder(
        order,
        planId: plan.planId,
        createdAt: _clock(),
      ),
    );
    return _Ready(order);
  }

  // ---------------------------------------------------------------------------
  // 4–5. Verify, then confirm with GET /subscriptions/current
  // ---------------------------------------------------------------------------

  Future<PaymentResult> _verifyAndConfirm(
    RazorpayCheckoutSuccess payment,
    CheckoutPlan plan,
    int userId, {
    required bool isTestKey,
  }) async {
    try {
      await _remote.verifyPayment(payment);
    } on UnauthorizedException catch (e) {
      if (e.statusCode == 401) return const PaymentUnauthorized();
      return const PaymentPending(paymentConfirmingMessage);
    } on AppException catch (e) {
      if (_isRejection(e)) {
        // The backend checked and refused it. The order stays saved: only
        // the server's own status settles it.
        return const PaymentFailed(
          'We couldn’t verify this payment, so your plan was not activated. '
          'If money was deducted, it will be settled automatically — please '
          'don’t pay again yet.',
        );
      }
      return const PaymentPending(paymentConfirmingMessage);
    }
    return _confirm(payment, plan, userId, isTestKey: isTestKey);
  }

  Future<PaymentResult> _confirm(
    RazorpayCheckoutSuccess payment,
    CheckoutPlan plan,
    int userId, {
    required bool isTestKey,
  }) async {
    for (var attempt = 0; attempt <= _confirmDelays.length; attempt++) {
      if (attempt > 0) {
        await _sleep(_confirmDelays[attempt - 1]);
        try {
          final status = await _remote.fetchPaymentStatus(payment.orderId);
          if (status.state == PaymentOrderState.closed) {
            await _clear(userId, payment.orderId);
            return const PaymentFailed(
              'The payment was not completed, so your plan was not '
              'activated. If money was deducted, it will be refunded '
              'automatically.',
            );
          }
        } on UnauthorizedException catch (e) {
          if (e.statusCode == 401) return const PaymentUnauthorized();
        } on AppException {
          // Informational only; the current subscription decides.
        }
      }
      try {
        final subscription = await _remote.fetchCurrentSubscription(
          userId: userId,
        );
        if (subscription != null &&
            subscription.isActiveFor(userId, _clock())) {
          await _clear(userId, payment.orderId);
          final confirmed = subscription.withPlanDetails(
            plan,
            transactionId: payment.paymentId,
          );
          return PaymentConfirmed(
            transactionId: confirmed.transactionId ?? payment.paymentId,
            subscription: confirmed,
            isTestMode: isTestKey,
          );
        }
      } on UnauthorizedException catch (e) {
        if (e.statusCode == 401) return const PaymentUnauthorized();
      } on AppException {
        // Try again after the next delay.
      }
    }
    return const PaymentPending(paymentConfirmingMessage);
  }

  Future<void> _clear(int userId, String orderId) {
    _sessionOrders.remove(orderId);
    return _pendingStore.clear(userId, orderId: orderId);
  }

  /// A definite "no" from the backend (bad signature, mismatched order, an
  /// explicit `success: false`) — as opposed to "could not ask".
  static bool _isRejection(AppException e) => switch (e) {
    ValidationException() => true,
    ServerException(:final statusCode?) =>
      statusCode >= 200 && statusCode < 500,
    _ => false,
  };

  static const _genericStartError =
      'We couldn’t start the payment. Please try again. No payment was taken.';

  static const _previousCheckFailed =
      'We couldn’t check your previous payment attempt. Check your '
      'connection and try again. No payment was taken.';

  /// Never the backend's raw text: a 422 is described from its `errors`
  /// keys only.
  static String _createOrderErrorMessage(AppException e) => switch (e) {
    ValidationException(:final fieldErrors)
        when fieldErrors.containsKey('plan_id') =>
      'This plan is not available any more. Please go back and choose a '
          'plan again. No payment was taken.',
    NetworkException() || RequestTimeoutException() =>
      'Unable to reach the server. Check your connection and try again. '
          'No payment was taken.',
    ServerException(statusCode: final status?) when status >= 500 =>
      'Our server is having trouble right now. Please try again in a '
          'moment. No payment was taken.',
    ServerException(statusCode: 404) =>
      'Online payment isn’t available right now. Please try again later. '
          'No payment was taken.',
    _ => _genericStartError,
  };
}

sealed class _Obtained {
  const _Obtained();
}

final class _Ready extends _Obtained {
  const _Ready(this.order);
  final RazorpayOrder order;
}

final class _Stop extends _Obtained {
  const _Stop(this.result);
  final PaymentResult result;
}

/// Re-learns the subscription from the BACKEND (the app may have been
/// killed mid-checkout, or a verify call lost):
///
///  1. If an order is still pending on this device, ask
///     `GET /payments/{order_id}/status`; a closed (failed/expired) or
///     unknown-to-the-server order stops being tracked.
///  2. Read `GET /subscriptions/current` — the only source of truth for
///     whether a plan is active. Once it is, the pending order is cleared.
///
/// Read-only GETs: safe to call on every launch and "Check status" tap.
class RazorpaySubscriptionReconciler {
  const RazorpaySubscriptionReconciler({
    required this._remote,
    required this._pendingStore,
  });

  final SubscriptionPaymentRemoteDataSource _remote;
  final PendingPaymentStore _pendingStore;

  /// Throws an [AppException] when the current subscription can't be read
  /// (including a 401, which the caller turns into a logout).
  Future<UserSubscription?> load(int userId) async {
    final pending = await reconcilePendingOrder(userId);
    final subscription = await _remote.fetchCurrentSubscription(userId: userId);
    if (subscription != null && pending != null) {
      await _pendingStore.clear(userId, orderId: pending.orderId);
    }
    return subscription;
  }

  /// The pending order still being tracked after asking the server, or
  /// null. A 401 is rethrown; any other failure keeps it for next time.
  Future<PendingPaymentOrder?> reconcilePendingOrder(int userId) async {
    final pending = await _pendingStore.read(userId);
    if (pending == null) return null;
    try {
      final status = await _remote.fetchPaymentStatus(pending.orderId);
      if (status.state == PaymentOrderState.closed) {
        await _pendingStore.clear(userId, orderId: pending.orderId);
        return null;
      }
      if (status.state == PaymentOrderState.paid &&
          !pending.isAwaitingConfirmation) {
        await _pendingStore.markSubmitted(userId, orderId: pending.orderId);
      }
    } on UnauthorizedException catch (e) {
      if (e.statusCode == 401) rethrow;
    } on ServerException catch (e) {
      if (e.statusCode == 404) {
        await _pendingStore.clear(userId, orderId: pending.orderId);
        return null;
      }
    } on AppException {
      // Kept for next time.
    }
    return pending;
  }
}
