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
    AppLogger.error(
      '<-- ERROR ${err.response?.statusCode} ${err.requestOptions.uri}',
    );
    handler.next(err);
  }
}
