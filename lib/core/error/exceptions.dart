/// Exceptions thrown by the data layer (network clients, local storage,
/// etc). These are caught and translated into [Failure]s for the
/// presentation layer to consume.
sealed class AppException implements Exception {
  const AppException(this.message);

  final String message;

  @override
  String toString() => message;
}

final class ServerException extends AppException {
  const ServerException(super.message, {this.statusCode});

  final int? statusCode;
}

final class NetworkException extends AppException {
  const NetworkException(super.message);
}

final class RequestTimeoutException extends AppException {
  const RequestTimeoutException(super.message);
}

final class ValidationException extends AppException {
  const ValidationException(super.message);
}

final class UnauthorizedException extends AppException {
  const UnauthorizedException(super.message);
}

final class CacheException extends AppException {
  const CacheException(super.message);
}

final class UnknownException extends AppException {
  const UnknownException(super.message);
}
