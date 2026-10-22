import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../config/app_config.dart';
import '../error/exceptions.dart';
import 'interceptors/logging_interceptor.dart';
import 'network_exceptions.dart';

/// Thin wrapper around [Dio] providing a single, testable entry point for
/// HTTP requests.
///
/// This class intentionally does not define any business endpoints —
/// feature data sources should call [get]/[post]/[put]/[delete] with the
/// paths defined in `ApiEndpoints` once those are populated from the
/// client's API documentation.
class ApiClient {
  ApiClient({Dio? dio, List<Interceptor> interceptors = const []})
    : _interceptors = interceptors,
      _ownsDio = dio == null,
      _dio = dio ?? _buildDio(interceptors);

  final List<Interceptor> _interceptors;

  /// Whether this client created its own [Dio] (and so may recreate it on a
  /// connection-level failure) versus one injected by a caller — e.g. a test
  /// supplying its own mock, which must never be silently swapped out.
  final bool _ownsDio;

  Dio _dio;

  static Dio _buildDio(List<Interceptor> interceptors) {
    final dio = Dio(
      BaseOptions(
        baseUrl: AppConfig.apiBaseUrl,
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
      ),
    );
    dio.interceptors.addAll(interceptors);
    if (kDebugMode) {
      dio.interceptors.add(LoggingInterceptor());
    }
    return dio;
  }

  /// GET is idempotent, so — unlike [post]/[put]/[patch]/[delete] — it gets one
  /// automatic retry when the failure is connection-level (DNS/socket/
  /// timeout) rather than an HTTP response. A single transient network
  /// hiccup (e.g. right after the OS hands off between networks) shouldn't
  /// force the user to tap Retry by hand. A real HTTP error (401/403/429/
  /// 5xx) is never retried here — it's returned as-is on the first attempt.
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => _requestWithConnectionRetry(
    () => _dio.get<T>(path, queryParameters: queryParameters, options: options),
  );

  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => _request(
    () => _dio.post<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
    ),
  );

  Future<Response<T>> put<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => _request(
    () => _dio.put<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
    ),
  );

  Future<Response<T>> patch<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => _request(
    () => _dio.patch<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
    ),
  );

  Future<Response<T>> delete<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => _request(
    () => _dio.delete<T>(
      path,
      data: data,
      queryParameters: queryParameters,
      options: options,
    ),
  );

  Future<Response<T>> _request<T>(
    Future<Response<T>> Function() request,
  ) async {
    try {
      return await request();
    } on DioException catch (e) {
      throw mapDioException(e);
    } catch (e) {
      throw UnknownException(e.toString());
    }
  }

  /// Same as [_request], but for GET only: one bounded retry when — and
  /// only when — the first attempt failed at the connection level rather
  /// than with an HTTP response.
  ///
  /// Before retrying, the underlying [Dio] client (and with it, its
  /// `HttpClient` connection pool) is recreated, so the retry is a genuinely
  /// fresh connection attempt rather than a second try through whatever
  /// state the same client was left in — cheap insurance against a pooled
  /// connection left over from before a network transition (e.g. Wi-Fi/
  /// mobile data handoff).
  Future<Response<T>> _requestWithConnectionRetry<T>(
    Future<Response<T>> Function() request,
  ) async {
    try {
      return await request();
    } on DioException catch (e) {
      if (!_isConnectionLevelFailure(e)) {
        throw mapDioException(e);
      }
      if (_ownsDio) _recreateDio();
      try {
        return await request();
      } on DioException catch (retry) {
        throw mapDioException(retry);
      }
    } catch (e) {
      throw UnknownException(e.toString());
    }
  }

  /// True for failures below the HTTP layer — DNS lookup, socket connect,
  /// or the connect/receive timeout expiring — where simply trying again
  /// (a fresh connection attempt) is safe and can succeed. False for a
  /// completed HTTP response (badResponse), a bad certificate, or a
  /// cancellation, none of which a bare retry can fix.
  bool _isConnectionLevelFailure(DioException e) =>
      e.type == DioExceptionType.connectionError ||
      e.type == DioExceptionType.connectionTimeout ||
      e.type == DioExceptionType.receiveTimeout;

  void _recreateDio() {
    _dio.close(force: true);
    _dio = _buildDio(_interceptors);
  }
}
