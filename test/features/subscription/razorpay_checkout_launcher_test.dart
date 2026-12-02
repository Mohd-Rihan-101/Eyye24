import 'package:flutter_test/flutter_test.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import 'package:eyye24_app/features/subscription/data/razorpay_checkout_launcher.dart';
import 'package:eyye24_app/features/subscription/domain/razorpay_payment.dart';

/// Scriptable stand-in for the `razorpay_flutter` [Razorpay] class.
class FakeRazorpaySdk implements RazorpaySdk {
  FakeRazorpaySdk({this.onOpen, this.throwOnOn = false});

  /// Called by [open]; emits events via [emit] the way the plugin would.
  final void Function(FakeRazorpaySdk sdk)? onOpen;
  final bool throwOnOn;

  final Map<String, Function> handlers = {};
  Map<String, dynamic>? openedWith;
  int clearCalls = 0;

  void emit(String event, Object? payload) => handlers[event]?.call(payload);

  @override
  void on(String event, Function handler) {
    handlers[event] = handler;
    // Like the plugin's unawaited `_resync`: an async platform error.
    if (throwOnOn) Future<void>.error(StateError('resync failed'));
  }

  @override
  void open(Map<String, dynamic> options) {
    openedWith = options;
    onOpen?.call(this);
  }

  @override
  void clear() {
    clearCalls++;
    handlers.clear();
  }
}

const _order = RazorpayOrder(
  orderId: 'order_TEST123',
  keyId: 'rzp_test_abc',
  amountPaise: 100,
  currency: 'INR',
);

const _request = RazorpayCheckoutRequest(order: _order, planName: 'Trial');

SdkRazorpayCheckoutLauncher _launcher(FakeRazorpaySdk sdk) =>
    SdkRazorpayCheckoutLauncher(
      sdkFactory: () => sdk,
      isSupportedPlatform: () => true,
    );

void main() {
  test('success callback -> success with all three values', () async {
    final sdk = FakeRazorpaySdk(
      onOpen: (s) => s.emit(
        Razorpay.EVENT_PAYMENT_SUCCESS,
        PaymentSuccessResponse('pay_1', 'order_TEST123', 'sig_1', null),
      ),
    );
    final result = await _launcher(sdk).open(_request);

    expect(result, isA<RazorpayCheckoutSuccess>());
    final success = result as RazorpayCheckoutSuccess;
    expect(success.toVerifyJson(), {
      'razorpay_payment_id': 'pay_1',
      'razorpay_order_id': 'order_TEST123',
      'razorpay_signature': 'sig_1',
    });
    expect(sdk.openedWith!['order_id'], 'order_TEST123');
    expect(sdk.openedWith!['key'], 'rzp_test_abc');
    // Listeners are cleared once the checkout ends.
    expect(sdk.clearCalls, 1);
    expect(sdk.handlers, isEmpty);
  });

  test('failure callback -> failure with Razorpay description', () async {
    final sdk = FakeRazorpaySdk(
      onOpen: (s) => s.emit(
        Razorpay.EVENT_PAYMENT_ERROR,
        PaymentFailureResponse(
          Razorpay.NETWORK_ERROR,
          '{"error":{"description":"Card declined"}}',
          null,
        ),
      ),
    );
    final result = await _launcher(sdk).open(_request);
    expect(result, isA<RazorpayCheckoutFailure>());
    expect((result as RazorpayCheckoutFailure).description, 'Card declined');
    expect(sdk.clearCalls, 1);
  });

  test('closing checkout (PAYMENT_CANCELLED) -> cancelled', () async {
    final sdk = FakeRazorpaySdk(
      onOpen: (s) => s.emit(
        Razorpay.EVENT_PAYMENT_ERROR,
        PaymentFailureResponse(Razorpay.PAYMENT_CANCELLED, 'cancelled', null),
      ),
    );
    expect(
      await _launcher(sdk).open(_request),
      isA<RazorpayCheckoutCancelled>(),
    );
  });

  test('external wallet -> external wallet (not paid)', () async {
    final sdk = FakeRazorpaySdk(
      onOpen: (s) => s.emit(
        Razorpay.EVENT_EXTERNAL_WALLET,
        ExternalWalletResponse('paytm'),
      ),
    );
    final result = await _launcher(sdk).open(_request);
    expect(result, isA<RazorpayCheckoutExternalWallet>());
    expect((result as RazorpayCheckoutExternalWallet).walletName, 'paytm');
  });

  test('unknown native result -> failure, never hangs', () async {
    final sdk = FakeRazorpaySdk(
      onOpen: (s) => s.emit(razorpayUnknownResultEvent, null),
    );
    expect(await _launcher(sdk).open(_request), isA<RazorpayCheckoutFailure>());
  });

  test('duplicate callbacks: only the first one counts', () async {
    final sdk = FakeRazorpaySdk(
      onOpen: (s) {
        s.emit(
          Razorpay.EVENT_PAYMENT_ERROR,
          PaymentFailureResponse(Razorpay.PAYMENT_CANCELLED, null, null),
        );
        s.emit(
          Razorpay.EVENT_PAYMENT_SUCCESS,
          PaymentSuccessResponse('pay_1', 'order_TEST123', 'sig_1', null),
        );
      },
    );
    expect(
      await _launcher(sdk).open(_request),
      isA<RazorpayCheckoutCancelled>(),
    );
  });

  test('a stale result for another order (resync) is ignored', () async {
    final sdk = FakeRazorpaySdk(
      onOpen: (s) {
        s.emit(
          Razorpay.EVENT_PAYMENT_SUCCESS,
          PaymentSuccessResponse('pay_old', 'order_OLD', 'sig_old', null),
        );
        s.emit(
          Razorpay.EVENT_PAYMENT_ERROR,
          PaymentFailureResponse(Razorpay.PAYMENT_CANCELLED, null, null),
        );
      },
    );
    expect(
      await _launcher(sdk).open(_request),
      isA<RazorpayCheckoutCancelled>(),
    );
  });

  test('a second open while checkout is showing is refused', () async {
    final first = FakeRazorpaySdk(); // never completes on its own
    final launcher = _launcher(first);

    final pending = launcher.open(_request);
    await Future<void>.delayed(Duration.zero);
    final second = await launcher.open(_request);
    expect(second, isA<RazorpayCheckoutFailure>());
    expect(
      (second as RazorpayCheckoutFailure).description,
      contains('already in progress'),
    );

    first.emit(
      Razorpay.EVENT_PAYMENT_ERROR,
      PaymentFailureResponse(Razorpay.PAYMENT_CANCELLED, null, null),
    );
    expect(await pending, isA<RazorpayCheckoutCancelled>());
  });

  test('open throwing asynchronously (missing plugin) -> failure', () async {
    final sdk = FakeRazorpaySdk(
      throwOnOn: true,
      onOpen: (_) => Future<void>.error(StateError('MissingPluginException')),
    );
    final result = await _launcher(sdk).open(_request);
    expect(result, isA<RazorpayCheckoutFailure>());
    expect(sdk.clearCalls, 1);
  });

  test('SDK constructor throwing -> failure', () async {
    final launcher = SdkRazorpayCheckoutLauncher(
      sdkFactory: () => throw StateError('no plugin'),
      isSupportedPlatform: () => true,
    );
    expect(await launcher.open(_request), isA<RazorpayCheckoutFailure>());
  });

  test('unsupported platform -> failure without creating the SDK', () async {
    var created = false;
    final launcher = SdkRazorpayCheckoutLauncher(
      sdkFactory: () {
        created = true;
        return FakeRazorpaySdk();
      },
      isSupportedPlatform: () => false,
    );
    expect(await launcher.open(_request), isA<RazorpayCheckoutFailure>());
    expect(created, isFalse);
  });

  group('mapRazorpaySuccess', () {
    test('missing signature -> failure (nothing to verify)', () {
      expect(
        mapRazorpaySuccess(
          paymentId: 'pay_1',
          orderId: 'order_TEST123',
          signature: null,
          expectedOrderId: 'order_TEST123',
        ),
        isA<RazorpayCheckoutFailure>(),
      );
    });
  });

  group('mapRazorpayFailure', () {
    test('reads description from responseBody', () {
      final result = mapRazorpayFailure(
        code: Razorpay.NETWORK_ERROR,
        message: null,
        responseBody: {
          'error': {'description': 'Bank down'},
        },
        expectedOrderId: 'order_TEST123',
      );
      expect((result as RazorpayCheckoutFailure).description, 'Bank down');
    });

    test('failure for another order is ignored', () {
      expect(
        mapRazorpayFailure(
          code: Razorpay.NETWORK_ERROR,
          message: '{"error":{"metadata":{"order_id":"order_OLD"}}}',
          responseBody: null,
          expectedOrderId: 'order_TEST123',
        ),
        isNull,
      );
    });
  });
}
