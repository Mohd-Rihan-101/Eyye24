import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../domain/razorpay_payment.dart';

/// Opens Razorpay Standard Checkout and reports how it ended — exactly
/// once per [open].
///
/// It only reports what the device saw. A [RazorpayCheckoutSuccess] is NOT
/// proof of payment: the caller must have the backend verify it.
abstract class RazorpayCheckoutLauncher {
  Future<RazorpayCheckoutResult> open(RazorpayCheckoutRequest request);
}

/// The slice of the `razorpay_flutter` [Razorpay] class this app uses —
/// so the callback handling can be tested without the platform plugin.
abstract class RazorpaySdk {
  void on(String event, Function handler);
  void open(Map<String, dynamic> options);
  void clear();
}

class _PluginRazorpaySdk implements RazorpaySdk {
  final Razorpay _razorpay = Razorpay();

  @override
  void on(String event, Function handler) => _razorpay.on(event, handler);

  @override
  void open(Map<String, dynamic> options) => _razorpay.open(options);

  @override
  void clear() => _razorpay.clear();
}

/// The plugin supports Android and iOS only.
bool get isRazorpaySupportedPlatform =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// [RazorpayCheckoutLauncher] on the official `razorpay_flutter` plugin.
///
///  * A fresh SDK instance per checkout; its listeners are cleared as soon
///    as the checkout ends, so a late or repeated callback can never reach
///    a finished purchase.
///  * Only the FIRST relevant callback completes the checkout; any further
///    one is ignored (duplicate-callback guard).
///  * Every `Razorpay.on` call makes the plugin "resync", which can replay
///    a result left over from an EARLIER checkout (e.g. after the Android
///    activity was recreated). A result that names a different order is
///    ignored: only the backend's order status decides what happened to
///    that older order.
///  * A second [open] while one is still showing is refused.
///  * `Razorpay.open` fails asynchronously on a broken/missing plugin; it
///    is run in a guarded zone so that becomes a failure result instead of
///    an uncaught error.
class SdkRazorpayCheckoutLauncher implements RazorpayCheckoutLauncher {
  SdkRazorpayCheckoutLauncher({
    RazorpaySdk Function()? sdkFactory,
    bool Function()? isSupportedPlatform,
  }) : _sdkFactory = sdkFactory ?? _PluginRazorpaySdk.new,
       _isSupportedPlatform =
           isSupportedPlatform ?? (() => isRazorpaySupportedPlatform);

  final RazorpaySdk Function() _sdkFactory;
  final bool Function() _isSupportedPlatform;

  bool _isOpen = false;

  static const _openFailed = RazorpayCheckoutFailure(
    description: 'Razorpay Checkout could not be opened on this device.',
  );

  @override
  Future<RazorpayCheckoutResult> open(RazorpayCheckoutRequest request) async {
    if (_isOpen) {
      return const RazorpayCheckoutFailure(
        description: 'A payment is already in progress.',
      );
    }
    if (!_isSupportedPlatform()) {
      return const RazorpayCheckoutFailure(
        description: 'Razorpay Checkout is available on Android and iOS only.',
      );
    }

    final RazorpaySdk sdk;
    try {
      sdk = _sdkFactory();
    } catch (_) {
      return _openFailed;
    }

    _isOpen = true;
    final orderId = request.order.orderId;
    final completer = Completer<RazorpayCheckoutResult>();
    void finish(RazorpayCheckoutResult? result) {
      if (result == null || completer.isCompleted) return;
      completer.complete(result);
    }

    try {
      // `on` fires an unawaited `resync` platform call; if that throws (e.g.
      // the plugin is missing) swallow it here — a broken plugin is reported
      // by `open` below, and a failed resync must not end a live checkout.
      runZonedGuarded(() => _register(sdk, orderId, finish), (_, _) {});

      runZonedGuarded(
        () => sdk.open(request.toOptions()),
        (_, _) => finish(_openFailed),
      );
      return await completer.future;
    } catch (_) {
      finish(_openFailed);
      return completer.future;
    } finally {
      try {
        sdk.clear();
      } catch (_) {}
      _isOpen = false;
    }
  }

  static void _register(
    RazorpaySdk sdk,
    String orderId,
    void Function(RazorpayCheckoutResult?) finish,
  ) {
    sdk
      ..on(Razorpay.EVENT_PAYMENT_SUCCESS, (Object? response) {
        finish(
          response is PaymentSuccessResponse
              ? mapRazorpaySuccess(
                  paymentId: response.paymentId,
                  orderId: response.orderId,
                  signature: response.signature,
                  expectedOrderId: orderId,
                )
              : const RazorpayCheckoutFailure(),
        );
      })
      ..on(Razorpay.EVENT_PAYMENT_ERROR, (Object? response) {
        finish(
          response is PaymentFailureResponse
              ? mapRazorpayFailure(
                  code: response.code,
                  message: response.message,
                  responseBody: response.error,
                  expectedOrderId: orderId,
                )
              : const RazorpayCheckoutFailure(),
        );
      })
      ..on(Razorpay.EVENT_EXTERNAL_WALLET, (Object? response) {
        finish(
          RazorpayCheckoutExternalWallet(
            response is ExternalWalletResponse ? response.walletName : null,
          ),
        );
      })
      // The plugin emits an unrecognised native result as 'error'; without
      // a listener the checkout would never complete.
      ..on(razorpayUnknownResultEvent, (Object? _) {
        finish(
          const RazorpayCheckoutFailure(
            code: Razorpay.UNKNOWN_ERROR,
            description: 'Razorpay returned an unknown result.',
          ),
        );
      });
  }
}

/// Event name `razorpay_flutter` uses for a native result of unknown type.
const String razorpayUnknownResultEvent = 'error';

/// The success callback. Null = it belongs to another order (a stale
/// resync) and must be ignored. Missing values are a failure: without all
/// three, the backend cannot verify anything.
RazorpayCheckoutResult? mapRazorpaySuccess({
  required String? paymentId,
  required String? orderId,
  required String? signature,
  required String expectedOrderId,
}) {
  if (orderId != null && orderId.isNotEmpty && orderId != expectedOrderId) {
    return null;
  }
  if (paymentId == null ||
      paymentId.isEmpty ||
      signature == null ||
      signature.isEmpty) {
    return const RazorpayCheckoutFailure(
      description: 'Razorpay returned an incomplete payment response.',
    );
  }
  return RazorpayCheckoutSuccess(
    paymentId: paymentId,
    orderId: expectedOrderId,
    signature: signature,
  );
}

/// The error callback: [Razorpay.PAYMENT_CANCELLED] is the user closing
/// checkout. Null = the error names another order (stale resync).
///
/// Razorpay's `message` is often a JSON string
/// `{"error": {"description": ..., "metadata": {"order_id": ...}}}`; only
/// the description and order ID are read from it.
RazorpayCheckoutResult? mapRazorpayFailure({
  required int? code,
  required String? message,
  required Map<dynamic, dynamic>? responseBody,
  required String expectedOrderId,
}) {
  final error = _errorObject(responseBody) ?? _errorObject(_decode(message));
  final metadata = error?['metadata'];
  final failedOrderId = metadata is Map ? metadata['order_id'] : null;
  if (failedOrderId is String &&
      failedOrderId.isNotEmpty &&
      failedOrderId != expectedOrderId) {
    return null;
  }
  if (code == Razorpay.PAYMENT_CANCELLED) {
    return const RazorpayCheckoutCancelled();
  }
  final description = error?['description'];
  return RazorpayCheckoutFailure(
    code: code,
    description: description is String && description.trim().isNotEmpty
        ? description.trim()
        : null,
  );
}

Map<dynamic, dynamic>? _errorObject(Object? body) {
  if (body is! Map) return null;
  final error = body['error'];
  return error is Map ? error : null;
}

Object? _decode(String? message) {
  if (message == null || !message.trimLeft().startsWith('{')) return null;
  try {
    return jsonDecode(message);
  } on FormatException {
    return null;
  }
}
