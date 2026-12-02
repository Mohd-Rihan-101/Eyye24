import 'package:dio/dio.dart';

import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../domain/payment_backend_contract.dart';
import '../domain/plan_option.dart';
import '../domain/razorpay_payment.dart';
import '../domain/user_subscription.dart';

/// Plans and the Razorpay subscription-payment endpoints (VERIFIED paths),
/// on the shared authenticated client (the `AuthInterceptor` attaches the
/// bearer token). The user is identified by that token only — no
/// `user_id` and never an amount is sent: the backend prices the plan.
///
/// A body that does not match the contract is a [ServerException], never a
/// guessed value. `LoggingInterceptor` logs only method, URL and status —
/// never bodies, so payment IDs, signatures and customer details are not
/// logged. POSTs are never retried; `ApiClient` retries a GET once on a
/// connection-level failure.
abstract class SubscriptionPaymentRemoteDataSource {
  /// `GET /plans` — only active (`status == "1"`) plans, backend order.
  Future<List<PlanOption>> fetchPlans();

  /// `POST /create-order` `{plan_id}`.
  Future<RazorpayOrder> createOrder({required int planId});

  /// `POST /verify-payment` with the three checkout values. Completes
  /// normally when the backend accepted the submission (any 2xx); it does
  /// NOT mean the plan is active. A 2xx body with `success: false` throws a
  /// [ServerException] carrying that 2xx status (a definite refusal).
  Future<void> verifyPayment(RazorpayCheckoutSuccess payment);

  /// `GET /payments/{order_id}/status`.
  Future<PaymentOrderStatus> fetchPaymentStatus(String orderId);

  /// `GET /subscriptions/current`: the active subscription (its
  /// [UserSubscription.serverIsActive] is true), or null when `is_active`
  /// is false.
  Future<UserSubscription?> fetchCurrentSubscription({required int userId});
}

class SubscriptionPaymentRemoteDataSourceImpl
    implements SubscriptionPaymentRemoteDataSource {
  SubscriptionPaymentRemoteDataSourceImpl(this._client);

  final ApiClient _client;

  static final _json = Options(
    headers: {'Accept': 'application/json', 'Content-Type': 'application/json'},
  );

  @override
  Future<List<PlanOption>> fetchPlans() async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.plans,
      options: _json,
    );
    final data = _data(response);
    return _parse(() => parsePlans(data));
  }

  @override
  Future<RazorpayOrder> createOrder({required int planId}) async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.createOrder,
      data: {'plan_id': planId},
      options: _json,
    );
    final data = _data(response);
    return _parse(() => RazorpayOrder.fromData(_map(data)));
  }

  @override
  Future<void> verifyPayment(RazorpayCheckoutSuccess payment) async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.verifyPayment,
      data: payment.toVerifyJson(),
      options: _json,
    );
    if (!isVerifySubmitted(response.data)) {
      throw ServerException(
        'The payment could not be verified.',
        statusCode: response.statusCode,
      );
    }
  }

  @override
  Future<PaymentOrderStatus> fetchPaymentStatus(String orderId) async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.paymentStatus(orderId),
      options: _json,
    );
    final data = _data(response);
    return _parse(() => PaymentOrderStatus.fromData(_map(data)));
  }

  @override
  Future<UserSubscription?> fetchCurrentSubscription({
    required int userId,
  }) async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.currentSubscription,
      options: _json,
    );
    final data = _data(response);
    return _parse(() => parseCurrentSubscription(data, userId: userId));
  }

  /// The `data` of the `{success, message, data}` envelope. A non-JSON
  /// body or `success: false` is a [ServerException]. Its message is the
  /// backend's, for diagnostics only: the UI never shows it verbatim.
  static Object? _data(Response<dynamic> response) {
    final body = response.data;
    if (body is! Map) {
      throw ServerException(
        'The server returned an unexpected response.',
        statusCode: response.statusCode,
      );
    }
    if (body['success'] == false) {
      final message = body['message'];
      throw ServerException(
        message is String && message.trim().isNotEmpty
            ? message
            : 'The server could not complete the request.',
        statusCode: response.statusCode,
      );
    }
    return body['data'];
  }

  static Map<String, dynamic> _map(Object? data) {
    if (data is! Map) throw const FormatException('Expected an object.');
    return data.cast<String, dynamic>();
  }

  static T _parse<T>(T Function() parse) {
    try {
      return parse();
    } on FormatException {
      throw const ServerException(
        'The server returned an unexpected response.',
      );
    }
  }
}
