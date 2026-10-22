import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/network_exceptions.dart';

DioException _httpError(
  int status, {
  Object? body,
  Map<String, String>? headers,
}) {
  final options = RequestOptions(path: '/auth/send-otp');
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: options,
      statusCode: status,
      data: body,
      headers: Headers.fromMap({
        for (final e in (headers ?? {}).entries) e.key: [e.value],
      }),
    ),
  );
}

DioException _typed(DioExceptionType type) => DioException(
  requestOptions: RequestOptions(path: '/auth/send-otp'),
  type: type,
);

void main() {
  group('mapDioException: HTTP responses are never "network" errors', () {
    test('422 -> ValidationException with the backend message', () {
      final e = mapDioException(
        _httpError(422, body: {'message': 'Bad mobile'}),
      );
      expect(e, isA<ValidationException>());
      expect(e.message, 'Bad mobile');
    });

    test('429 -> ServerException(429) carrying retry_after', () {
      final e = mapDioException(
        _httpError(429, body: {'message': 'Slow down', 'retry_after': 45}),
      );
      expect(e, isA<ServerException>());
      expect((e as ServerException).statusCode, 429);
      expect(e.retryAfterSeconds, 45);
    });

    test('retry_after is read from a numeric string, nested data, '
        'resend_after, or the Retry-After header', () {
      int? read(DioException d) =>
          (mapDioException(d) as ServerException).retryAfterSeconds;

      expect(read(_httpError(429, body: {'retry_after': '30'})), 30);
      expect(read(_httpError(429, body: {'retry_after': 12.0})), 12);
      expect(
        read(
          _httpError(
            429,
            body: {
              'data': {'retry_after': 20},
            },
          ),
        ),
        20,
      );
      expect(read(_httpError(429, body: {'resend_after': 60})), 60);
      expect(
        read(_httpError(429, body: {}, headers: {'retry-after': '15'})),
        15,
      );
      expect(read(_httpError(429, body: {'message': 'x'})), isNull);
    });

    test('500/502/503 -> ServerException with the status', () {
      for (final s in [500, 502, 503]) {
        final e = mapDioException(_httpError(s));
        expect(e, isA<ServerException>());
        expect((e as ServerException).statusCode, s);
      }
    });

    test('401 and 403 -> UnauthorizedException', () {
      expect(mapDioException(_httpError(401)), isA<UnauthorizedException>());
      expect(mapDioException(_httpError(403)), isA<UnauthorizedException>());
    });
  });

  group('mapDioException: connection-level failures', () {
    test('connectionError -> NetworkException', () {
      expect(
        mapDioException(_typed(DioExceptionType.connectionError)),
        isA<NetworkException>(),
      );
    });

    test('connection/receive timeouts -> RequestTimeoutException', () {
      expect(
        mapDioException(_typed(DioExceptionType.connectionTimeout)),
        isA<RequestTimeoutException>(),
      );
      expect(
        mapDioException(_typed(DioExceptionType.receiveTimeout)),
        isA<RequestTimeoutException>(),
      );
    });
  });
}
