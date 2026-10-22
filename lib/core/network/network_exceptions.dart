import 'package:dio/dio.dart';

import '../error/exceptions.dart';

/// Maps a [DioException] to an [AppException] so the rest of the app never
/// depends on Dio types directly.
///
/// Never logs or includes request/response headers (Authorization) or
/// bodies beyond the backend's own `message`/`retry_after` fields.
AppException mapDioException(DioException exception) {
  switch (exception.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.transformTimeout:
      return const RequestTimeoutException('The request timed out.');

    case DioExceptionType.connectionError:
      return const NetworkException(
        'Unable to reach the server. Check your connection.',
      );

    case DioExceptionType.badCertificate:
      return const NetworkException(
        'A secure connection could not be established.',
      );

    case DioExceptionType.cancel:
      return const UnknownException('The request was cancelled.');

    case DioExceptionType.badResponse:
      final statusCode = exception.response?.statusCode;
      final backendMessage = _backendMessage(exception.response);
      final retryAfter = _retryAfter(exception.response);

      if (statusCode == 401 || statusCode == 403) {
        return UnauthorizedException(
          backendMessage ?? 'You are not authorized to perform this action.',
          statusCode: statusCode,
        );
      }
      if (statusCode == 422) {
        return ValidationException(
          backendMessage ?? 'Invalid request.',
          fieldErrors: _fieldErrors(exception.response),
        );
      }
      return ServerException(
        backendMessage ?? 'The server returned an unexpected response.',
        statusCode: statusCode,
        retryAfterSeconds: retryAfter,
      );

    case DioExceptionType.unknown:
      return const UnknownException('An unexpected error occurred.');
  }
}

/// Extracts the backend's own `message` field from a typical
/// `{"success": false, "message": "..."}` error body, when present.
String? _backendMessage(Response? response) {
  final data = response?.data;
  if (data is Map) {
    final message = data['message'];
    if (message is String && message.trim().isNotEmpty) return message;
  }
  return null;
}

/// Extracts a 422 body's `errors` object (`{"field": ["msg", ...]}`), when
/// present. A single string per field is accepted too; any other shape is
/// ignored rather than guessed at.
Map<String, List<String>> _fieldErrors(Response? response) {
  final data = response?.data;
  if (data is! Map) return const {};
  final errors = data['errors'];
  if (errors is! Map) return const {};
  final result = <String, List<String>>{};
  errors.forEach((key, value) {
    final messages = switch (value) {
      String message => [message],
      List list => list.whereType<String>().toList(),
      _ => const <String>[],
    }.where((m) => m.trim().isNotEmpty).toList();
    if (key is String && messages.isNotEmpty) result[key] = messages;
  });
  return result;
}

/// Extracts `retry_after` from either the top level or a nested `data`
/// object of a 429 error body, when present.
int? _retryAfter(Response? response) {
  final data = response?.data;
  if (data is! Map) return null;
  final nested = data['data'];
  for (final source in [data, if (nested is Map) nested]) {
    for (final key in const ['retry_after', 'resend_after']) {
      final seconds = _asSeconds(source[key]);
      if (seconds != null) return seconds;
    }
  }
  // Standard HTTP header as a last resort.
  return _asSeconds(response?.headers.value('retry-after'));
}

/// Accepts an int, a double, or a numeric string ("45") — backends vary.
int? _asSeconds(Object? value) {
  if (value is num) return value.round();
  if (value is String) return int.tryParse(value.trim());
  return null;
}
