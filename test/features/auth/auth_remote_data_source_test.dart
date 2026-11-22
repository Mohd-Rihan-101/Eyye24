import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/network/interceptors/auth_interceptor.dart';
import 'package:eyye24_app/features/auth/data/auth_remote_data_source.dart';

import 'test_doubles.dart';

/// Records every outgoing request (and its body) and answers with [respond].
/// Nothing leaves the process: no real SMS is ever sent.
class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.respond);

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
      final bytes = await requestStream.expand((chunk) => chunk).toList();
      body = utf8.decode(bytes);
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

/// Always has a stale token stored, to prove the public OTP endpoints never
/// send it.
({AuthRemoteDataSourceImpl source, _RecordingAdapter adapter}) _setUp(
  ResponseBody Function(RequestOptions) respond,
) {
  final local = FakeAuthLocalStorage()
    ..token = 'stale-test-token'
    ..tokenType = 'Bearer';
  final adapter = _RecordingAdapter(respond);
  final dio = Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl))
    ..httpClientAdapter = adapter
    ..interceptors.add(AuthInterceptor(local));
  return (
    source: AuthRemoteDataSourceImpl(ApiClient(dio: dio)),
    adapter: adapter,
  );
}

Future<Object?> _errorOf(Future<Object?> Function() call) async {
  try {
    await call();
    return null;
  } catch (e) {
    return e;
  }
}

const _sendOk = {
  'success': true,
  'message': 'OTP sent successfully.',
  'data': {'expires_in': 300, 'resend_after': 60},
};

const _verifyOk = {
  'success': true,
  'message': 'Login successful.',
  'data': {
    'access_token': 'test-access-token',
    'token_type': 'Bearer',
    'is_profile_complete': true,
    'user': {'id': 11, 'mobile': '+919876543210', 'status': 'active'},
  },
};

void main() {
  group('send-otp', () {
    test('POSTs the E.164 mobile as JSON, without any stored token', () async {
      final s = _setUp((_) => _json(200, _sendOk));

      final result = await s.source.sendOtp('+919876543210');

      final request = s.adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/auth/send-otp');
      expect(request.headers['Accept'], 'application/json');
      expect(request.headers.containsKey('Authorization'), isFalse);
      expect(jsonDecode(s.adapter.bodies.single), {'mobile': '+919876543210'});
      expect(result.expiresIn, 300);
      expect(result.resendAfter, 60);
    });

    test('an otp field in the response is not exposed to the app', () async {
      final s = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {'expires_in': 300, 'resend_after': 60, 'otp': '482913'},
        }),
      );

      final result = await s.source.sendOtp('+919876543210');

      // SendOtpResult carries the timers only, so no caller can reach it.
      expect(result.expiresIn, 300);
      expect(result.resendAfter, 60);
      expect(result.toString(), isNot(contains('482913')));
    });

    test(
      'HTTP 200 with success:false is a failure, with its message',
      () async {
        final s = _setUp(
          (_) =>
              _json(200, {'success': false, 'message': 'SMS gateway failed.'}),
        );

        final error = await _errorOf(() => s.source.sendOtp('+919876543210'));

        expect(error, isA<ServerException>());
        expect((error! as ServerException).message, 'SMS gateway failed.');
      },
    );

    test('HTTP 200 without success:true or data is a failure', () async {
      for (final body in <Map<String, Object?>>[
        {'message': 'OTP sent.'},
        {'success': true},
        {
          'data': {'expires_in': 300, 'resend_after': 60},
        },
      ]) {
        final s = _setUp((_) => _json(200, body));
        expect(
          await _errorOf(() => s.source.sendOtp('+919876543210')),
          isA<ServerException>(),
        );
      }
    });

    test('a non-JSON HTTP 200 body is a failure', () async {
      final s = _setUp(
        (_) => ResponseBody.fromString(
          '<html>Error</html>',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html'],
          },
        ),
      );

      expect(
        await _errorOf(() => s.source.sendOtp('+919876543210')),
        isA<AppException>(),
      );
    });

    test('422 maps to a validation error', () async {
      final s = _setUp(
        (_) => _json(422, {'message': 'The mobile field is invalid.'}),
      );

      final error = await _errorOf(() => s.source.sendOtp('+1'));

      expect(error, isA<ValidationException>());
      expect((error! as ValidationException).message, contains('invalid'));
    });

    test('429 keeps the server wait time', () async {
      final s = _setUp(
        (_) => _json(429, {'message': 'Too many requests.', 'retry_after': 42}),
      );

      final error = await _errorOf(() => s.source.sendOtp('+919876543210'));

      expect(error, isA<ServerException>());
      expect((error! as ServerException).statusCode, 429);
      expect((error as ServerException).retryAfterSeconds, 42);
    });

    test('a connection failure is never retried: no duplicate SMS', () async {
      final s = _setUp(
        (options) => throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        ),
      );

      final error = await _errorOf(() => s.source.sendOtp('+919876543210'));

      expect(error, isA<NetworkException>());
      expect(s.adapter.requests, hasLength(1));
    });
  });

  test('resend-otp POSTs to its own endpoint with no stored token', () async {
    final s = _setUp((_) => _json(200, _sendOk));

    await s.source.resendOtp('+919876543210');

    final request = s.adapter.requests.single;
    expect(request.method, 'POST');
    expect(request.path, '/auth/resend-otp');
    expect(request.headers.containsKey('Authorization'), isFalse);
    expect(jsonDecode(s.adapter.bodies.single), {'mobile': '+919876543210'});
  });

  group('verify-otp', () {
    test('sends exactly the mobile and entered OTP, no stored token', () async {
      final s = _setUp((_) => _json(200, _verifyOk));

      final result = await s.source.verifyOtp(
        mobile: '+919876543210',
        otp: '048213',
      );

      final request = s.adapter.requests.single;
      expect(request.path, '/auth/verify-otp');
      expect(request.headers.containsKey('Authorization'), isFalse);
      expect(jsonDecode(s.adapter.bodies.single), {
        'mobile': '+919876543210',
        'otp': '048213',
      });
      expect(result.accessToken, 'test-access-token');
      expect(result.tokenType, 'Bearer');
      expect(result.isProfileComplete, isTrue);
      expect(result.user.id, 11);
    });

    test('HTTP 200 with success:false is a failure', () async {
      final s = _setUp(
        (_) => _json(200, {'success': false, 'message': 'Invalid OTP.'}),
      );

      final error = await _errorOf(
        () => s.source.verifyOtp(mobile: '+919876543210', otp: '000000'),
      );

      expect((error! as ServerException).message, 'Invalid OTP.');
    });

    test('a failure body carrying a token still fails', () async {
      final s = _setUp(
        (_) => _json(200, {
          'success': false,
          'message': 'Expired OTP.',
          'data': {'access_token': 'should-not-be-used'},
        }),
      );

      expect(
        await _errorOf(
          () => s.source.verifyOtp(mobile: '+919876543210', otp: '000000'),
        ),
        isA<ServerException>(),
      );
    });
  });

  test('an authenticated request sends the stored bearer token', () async {
    final s = _setUp(
      (_) => _json(200, {
        'success': true,
        'data': {
          'is_profile_complete': true,
          'user': {'id': 1, 'mobile': '+919876543210'},
        },
      }),
    );

    await s.source.fetchMe();

    expect(
      s.adapter.requests.single.headers['Authorization'],
      'Bearer stale-test-token',
    );
  });
}
