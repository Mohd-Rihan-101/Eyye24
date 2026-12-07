import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/network/interceptors/auth_interceptor.dart';
import 'package:eyye24_app/features/profile/data/account_deletion_remote_data_source.dart';

import '../auth/test_doubles.dart';

/// Records the outgoing request (and its body) and answers with [respond].
class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.respond);

  ResponseBody Function(RequestOptions options) respond;
  RequestOptions? request;
  String body = '';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
    if (requestStream != null) {
      final bytes = await requestStream.expand((chunk) => chunk).toList();
      body = utf8.decode(bytes);
    }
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

({AccountDeletionRemoteDataSourceImpl source, _RecordingAdapter adapter})
_setUp([ResponseBody Function(RequestOptions)? respond]) {
  final local = FakeAuthLocalStorage()
    ..token = 'test-token'
    ..tokenType = 'Bearer';
  final adapter = _RecordingAdapter(
    respond ??
        (_) => _json(200, {
          'success': true,
          'message':
              'If an account exists, a verification code has been '
              'requested.',
        }),
  );
  final dio = Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl))
    ..httpClientAdapter = adapter
    ..interceptors.add(AuthInterceptor(local));
  return (
    source: AccountDeletionRemoteDataSourceImpl(ApiClient(dio: dio)),
    adapter: adapter,
  );
}

void main() {
  group('POST /account/delete/send-otp', () {
    test('is sent with the Bearer token and no body', () async {
      final (:source, :adapter) = _setUp();

      await source.sendOtp();

      final request = adapter.request!;
      expect(request.method, 'POST');
      expect(
        request.uri.toString(),
        'https://eyye24.com/api/v1/account/delete/send-otp',
      );
      expect(request.headers['Authorization'], 'Bearer test-token');
      expect(request.headers['Accept'], 'application/json');
      expect(adapter.body, isEmpty);
    });

    test('a 200 with success:false is a failure with its message', () async {
      final (:source, adapter: _) = _setUp(
        (_) => _json(200, {'success': false, 'message': 'Try later.'}),
      );

      await expectLater(
        source.sendOtp(),
        throwsA(
          isA<ServerException>().having(
            (e) => e.message,
            'message',
            'Try '
                'later.',
          ),
        ),
      );
    });

    test('a 429 keeps retry_after', () async {
      final (:source, adapter: _) = _setUp(
        (_) => _json(429, {
          'success': false,
          'message': 'Too many requests.',
          'retry_after': 45,
        }),
      );

      await expectLater(
        source.sendOtp(),
        throwsA(
          isA<ServerException>()
              .having((e) => e.statusCode, 'statusCode', 429)
              .having((e) => e.retryAfterSeconds, 'retryAfter', 45),
        ),
      );
    });
  });

  group('DELETE /account/delete', () {
    test('sends the entered OTP and confirm:true as JSON with the Bearer '
        'token', () async {
      final (:source, :adapter) = _setUp(
        (_) => _json(200, {'success': true, 'message': 'Account deleted.'}),
      );

      await source.deleteAccount(otp: '482915');

      final request = adapter.request!;
      expect(request.method, 'DELETE');
      expect(
        request.uri.toString(),
        'https://eyye24.com/api/v1/account/delete',
      );
      expect(request.headers['Authorization'], 'Bearer test-token');
      expect(request.headers['Accept'], 'application/json');
      expect(request.contentType, startsWith('application/json'));
      expect(jsonDecode(adapter.body), {'otp': '482915', 'confirm': true});
    });

    test('a 200 with success:false is NOT a deletion', () async {
      final (:source, adapter: _) = _setUp(
        (_) => _json(200, {
          'success': false,
          'message': 'Account could not be deleted.',
        }),
      );

      await expectLater(
        source.deleteAccount(otp: '482915'),
        throwsA(
          isA<ServerException>().having(
            (e) => e.message,
            'message',
            'Account could not be deleted.',
          ),
        ),
      );
    });

    for (final (name, body) in [
      ('without the envelope', {'deleted': true}),
      ('with success missing', {'message': 'OK'}),
    ]) {
      test('a 200 $name is NOT a deletion', () async {
        final (:source, adapter: _) = _setUp((_) => _json(200, body));

        await expectLater(
          source.deleteAccount(otp: '482915'),
          throwsA(isA<ServerException>()),
        );
      });
    }

    test('a 422 (wrong or expired OTP) is a ValidationException with the '
        "backend's message", () async {
      final (:source, adapter: _) = _setUp(
        (_) => _json(422, {
          'success': false,
          'message': 'The OTP is invalid or has expired.',
          'errors': {
            'otp': ['The OTP is invalid or has expired.'],
          },
        }),
      );

      await expectLater(
        source.deleteAccount(otp: '000000'),
        throwsA(
          isA<ValidationException>().having(
            (e) => e.message,
            'message',
            'The OTP is invalid or has expired.',
          ),
        ),
      );
    });

    test('a 401 is an UnauthorizedException', () async {
      final (:source, adapter: _) = _setUp(
        (_) => _json(401, {'message': 'Unauthenticated.'}),
      );

      await expectLater(
        source.deleteAccount(otp: '482915'),
        throwsA(
          isA<UnauthorizedException>().having(
            (e) => e.statusCode,
            'statusCode',
            401,
          ),
        ),
      );
    });
  });
}
