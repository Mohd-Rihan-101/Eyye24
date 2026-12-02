import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/network/interceptors/auth_interceptor.dart';
import 'package:eyye24_app/features/subscription/data/subscription_payment_remote_data_source.dart';
import 'package:eyye24_app/features/subscription/domain/payment_backend_contract.dart';
import 'package:eyye24_app/features/subscription/domain/razorpay_payment.dart';

import '../../support/razorpay_test_doubles.dart';
import '../../support/subscription_test_doubles.dart';
import '../auth/test_doubles.dart';

/// Answers in-process; nothing reaches a server, no order is created.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);

  ResponseBody Function(RequestOptions options) respond;
  final List<RequestOptions> requests = [];
  final List<String> bodies = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    var body = '';
    if (requestStream != null) {
      body = utf8.decode(await requestStream.expand((c) => c).toList());
    }
    bodies.add(body);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

({SubscriptionPaymentRemoteDataSourceImpl source, _Adapter adapter}) _setUp(
  ResponseBody Function(RequestOptions) respond,
) {
  final local = FakeAuthLocalStorage()
    ..token = 'test-token'
    ..tokenType = 'Bearer';
  final adapter = _Adapter(respond);
  final dio = Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl))
    ..httpClientAdapter = adapter
    ..interceptors.add(AuthInterceptor(local));
  return (
    source: SubscriptionPaymentRemoteDataSourceImpl(ApiClient(dio: dio)),
    adapter: adapter,
  );
}

const _payment = RazorpayCheckoutSuccess(
  paymentId: testPaymentId,
  orderId: testOrderId,
  signature: testSignature,
);

/// Laravel's standard 422 body — no `success` key (verified).
const _laravel422 = {
  'message': 'The razorpay payment id field is required. (and 1 more error)',
  'errors': {
    'razorpay_payment_id': ['The razorpay payment id field is required.'],
    'razorpay_signature': ['The razorpay signature field is required.'],
  },
};

void main() {
  group('GET /plans', () {
    test('parses the verified shape: string price and status, items as '
        'features; inactive plans dropped', () async {
      final s = _setUp(
        (_) => _json(200, {'success': true, 'data': plansJson()}),
      );
      final plans = await s.source.fetchPlans();

      expect(s.adapter.requests.single.method, 'GET');
      expect(s.adapter.requests.single.path, '/plans');
      expect(
        s.adapter.requests.single.headers['Authorization'],
        'Bearer test-token',
      );
      expect(plans.map((p) => p.id), [1, 2]);
      expect(plans[0].name, 'Trial');
      expect(plans[0].pricePaise, 100);
      expect(plans[0].priceLabel, '₹1');
      expect(plans[0].features, hasLength(6));
      expect(plans[1].name, 'Family Plan – 2+ Members');
      expect(plans[1].pricePaise, 19900);
      expect(plans[1].priceLabel, '₹199');
      expect(plans[1].totalUsers, 2);
      expect(plans[1].features, hasLength(7));
    });

    test('data not a list -> ServerException, never invented plans', () async {
      final s = _setUp(
        (_) => _json(200, {'success': true, 'data': <String, dynamic>{}}),
      );
      await expectLater(s.source.fetchPlans(), throwsA(isA<ServerException>()));
    });

    test('401 -> UnauthorizedException(401)', () async {
      final s = _setUp((_) => _json(401, {'message': 'Unauthenticated.'}));
      await expectLater(
        s.source.fetchPlans(),
        throwsA(
          isA<UnauthorizedException>().having((e) => e.statusCode, 's', 401),
        ),
      );
    });
  });

  group('POST /create-order', () {
    test('sends ONLY the integer plan_id (no amount), bearer attached; '
        'parses the real body (key, customer prefill, ids)', () async {
      final s = _setUp(
        (_) => _json(200, {
          'success': true,
          'message': 'Order created successfully.',
          'data': createOrderJson(),
        }),
      );
      final order = await s.source.createOrder(planId: 1);

      final request = s.adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/create-order');
      expect(request.headers['Authorization'], 'Bearer test-token');
      expect(jsonDecode(s.adapter.bodies.single), {'plan_id': 1});
      expect(order.orderId, testOrderId);
      expect(order.keyId, testKeyId);
      expect(order.amountPaise, 100);
      expect(order.currency, 'INR');
      expect(order.customerName, testCustomerName);
      expect(order.customerMobile, testCustomerMobile);
      expect(order.subscriptionId, 77);
      expect(order.paymentOrderId, 41);
    });

    test('404 -> ServerException 404', () async {
      final s = _setUp((_) => _json(404, {'message': 'Not Found'}));
      await expectLater(
        s.source.createOrder(planId: 1),
        throwsA(
          isA<ServerException>().having((e) => e.statusCode, 'status', 404),
        ),
      );
    });

    test('malformed body (no key) -> ServerException, never guessed', () async {
      final s = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {'order_id': testOrderId, 'amount': 100, 'currency': 'INR'},
        }),
      );
      await expectLater(
        s.source.createOrder(planId: 1),
        throwsA(isA<ServerException>()),
      );
    });

    test('the old assumed "key_id" field is not accepted as the key', () async {
      final s = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {
            'order_id': testOrderId,
            'key_id': testKeyId,
            'amount': 100,
            'currency': 'INR',
          },
        }),
      );
      await expectLater(
        s.source.createOrder(planId: 1),
        throwsA(isA<ServerException>()),
      );
    });

    test(
      'success:false carries the backend message (for diagnostics)',
      () async {
        final s = _setUp(
          (_) => _json(200, {'success': false, 'message': 'Plan not found.'}),
        );
        await expectLater(
          s.source.createOrder(planId: 1),
          throwsA(
            isA<ServerException>().having(
              (e) => e.message,
              'm',
              'Plan not found.',
            ),
          ),
        );
      },
    );

    test('422 Laravel shape (no success key) -> ValidationException with '
        'the errors map', () async {
      final s = _setUp(
        (_) => _json(422, {
          'message': 'The selected plan id is invalid.',
          'errors': {
            'plan_id': ['The selected plan id is invalid.'],
          },
        }),
      );
      await expectLater(
        s.source.createOrder(planId: 99),
        throwsA(
          isA<ValidationException>().having(
            (e) => e.fieldErrors.keys,
            'fields',
            ['plan_id'],
          ),
        ),
      );
    });
  });

  group('POST /verify-payment', () {
    test('posts the three checkout values only; any 2xx = submitted '
        '(the unknown success body is not parsed)', () async {
      final s = _setUp((_) => _json(200, {'success': true, 'message': 'OK'}));
      await s.source.verifyPayment(_payment);
      expect(s.adapter.requests.single.method, 'POST');
      expect(s.adapter.requests.single.path, '/verify-payment');
      expect(jsonDecode(s.adapter.bodies.single), {
        'razorpay_order_id': testOrderId,
        'razorpay_payment_id': testPaymentId,
        'razorpay_signature': testSignature,
      });
    });

    test('2xx with no "verified" field and no data still counts as '
        'submitted', () async {
      final s = _setUp((_) => _json(200, {'success': true}));
      await expectLater(s.source.verifyPayment(_payment), completes);
    });

    test('2xx with success:false -> ServerException carrying the 2xx '
        'status (a definite refusal)', () async {
      final s = _setUp(
        (_) => _json(200, {'success': false, 'message': 'Signature mismatch'}),
      );
      await expectLater(
        s.source.verifyPayment(_payment),
        throwsA(isA<ServerException>().having((e) => e.statusCode, 's', 200)),
      );
    });

    test(
      '422 in Laravel\'s exact shape -> ValidationException, no crash',
      () async {
        final s = _setUp((_) => _json(422, _laravel422));
        await expectLater(
          s.source.verifyPayment(_payment),
          throwsA(
            isA<ValidationException>().having(
              (e) => e.fieldErrors.keys.toSet(),
              'fields',
              {'razorpay_payment_id', 'razorpay_signature'},
            ),
          ),
        );
      },
    );

    test('401 -> UnauthorizedException(401)', () async {
      final s = _setUp((_) => _json(401, {'message': 'Unauthenticated.'}));
      await expectLater(
        s.source.verifyPayment(_payment),
        throwsA(
          isA<UnauthorizedException>().having((e) => e.statusCode, 's', 401),
        ),
      );
    });
  });

  group('GET /payments/{order_id}/status', () {
    test('pending (the confirmed value) -> unpaid', () async {
      final s = _setUp(
        (_) => _json(200, {'success': true, 'data': paymentStatusJson()}),
      );
      final status = await s.source.fetchPaymentStatus(testOrderId);
      expect(s.adapter.requests.single.method, 'GET');
      expect(s.adapter.requests.single.path, '/payments/$testOrderId/status');
      expect(status.state, PaymentOrderState.unpaid);
      expect(status.rawStatus, 'pending');
    });

    test('an unrecognised status is "unknown", never paid', () async {
      final s = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': paymentStatusJson(status: 'processing_somehow'),
        }),
      );
      final status = await s.source.fetchPaymentStatus(testOrderId);
      expect(status.state, PaymentOrderState.unknown);
    });
  });

  group('GET /subscriptions/current', () {
    test('is_active:false + subscription:null (verified) -> none', () async {
      final s = _setUp(
        (_) => _json(200, {'success': true, 'data': inactiveCurrentJson}),
      );
      expect(await s.source.fetchCurrentSubscription(userId: 7), isNull);
      expect(s.adapter.requests.single.path, '/subscriptions/current');
    });

    test('is_active:true -> an active server record for this user', () async {
      final s = _setUp(
        (_) => _json(200, {'success': true, 'data': activeCurrentJson()}),
      );
      final sub = await s.source.fetchCurrentSubscription(userId: 7);
      expect(sub!.userId, 7);
      expect(sub.serverIsActive, isTrue);
      expect(sub.isActiveFor(7, DateTime.utc(2030)), isTrue);
      expect(sub.planName, 'Trial');
    });

    test(
      'is_active:false with a (pending) subscription object -> none',
      () async {
        final s = _setUp(
          (_) => _json(200, {
            'success': true,
            'data': {
              'is_active': false,
              'subscription': {'id': 77, 'status': 'pending'},
            },
          }),
        );
        expect(await s.source.fetchCurrentSubscription(userId: 7), isNull);
      },
    );

    test('missing is_active -> error, not "none"', () async {
      final s = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {'subscription': null},
        }),
      );
      await expectLater(
        s.source.fetchCurrentSubscription(userId: 7),
        throwsA(isA<ServerException>()),
      );
    });
  });
}
