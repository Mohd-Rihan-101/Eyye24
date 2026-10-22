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
  const ServerException(super.message, {this.statusCode, this.retryAfterSeconds});

  final int? statusCode;

  /// Seconds to wait before retrying, when the server provides one (e.g. a
  /// 429 response's `retry_after`).
  final int? retryAfterSeconds;
}

final class NetworkException extends AppException {
  const NetworkException(super.message);
}

final class RequestTimeoutException extends AppException {
  const RequestTimeoutException(super.message);
}

final class ValidationException extends AppException {
  const ValidationException(super.message, {this.fieldErrors = const {}});

  /// Per-field messages from a 422 body's `errors` object (e.g.
  /// `{"name": ["..."]}`), keyed by the backend field name. Empty when the
  /// backend sent none.
  final Map<String, List<String>> fieldErrors;
}

final class UnauthorizedException extends AppException {
  const UnauthorizedException(super.message, {this.statusCode});

  /// 401 (invalid/expired token) or 403 (forbidden/account status) — callers
  /// that need to react differently to the two should check this.
  final int? statusCode;
}

final class CacheException extends AppException {
  const CacheException(super.message);
}

final class UnknownException extends AppException {
  const UnknownException(super.message);
}
