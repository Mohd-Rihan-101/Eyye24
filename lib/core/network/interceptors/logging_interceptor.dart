import 'package:dio/dio.dart';

import '../../utils/app_logger.dart';

/// Logs outgoing requests and incoming responses in debug builds only.
///
/// Request/response bodies and headers (which may carry tokens or other
/// sensitive data) are intentionally not logged — only method, path, and
/// status code.
class LoggingInterceptor extends Interceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    AppLogger.debug('--> ${options.method} ${options.uri}');
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    AppLogger.debug(
      '<-- ${response.statusCode} ${response.requestOptions.uri}',
    );
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    // The failure TYPE and the underlying cause's TYPE (e.g. "unknown /
    // FormatException" for a header dart:io refused) — never the cause's
    // message, which can echo header values such as the bearer token.
    final cause = err.error == null ? '' : ' / ${err.error.runtimeType}';
    AppLogger.error(
      '<-- ERROR ${err.response?.statusCode ?? 'no response'} '
      '(${err.type.name}$cause) ${err.requestOptions.uri}',
    );
    handler.next(err);
  }
}
