import 'package:dio/dio.dart';

import '../error/exceptions.dart';

/// Maps a [DioException] to an [AppException] so the rest of the app never
/// depends on Dio types directly.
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
      return const NetworkException('A secure connection could not be established.');

    case DioExceptionType.cancel:
      return const UnknownException('The request was cancelled.');

    case DioExceptionType.badResponse:
      final statusCode = exception.response?.statusCode;
      if (statusCode == 401 || statusCode == 403) {
        return const UnauthorizedException('You are not authorized to perform this action.');
      }
      return ServerException(
        'The server returned an unexpected response.',
        statusCode: statusCode,
      );

    case DioExceptionType.unknown:
      return const UnknownException('An unexpected error occurred.');
  }
}
