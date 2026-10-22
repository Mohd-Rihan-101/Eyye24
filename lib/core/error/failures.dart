import 'exceptions.dart';

/// Presentation-layer representation of an [AppException].
///
/// Keeping this separate from [AppException] means UI code never needs to
/// depend on data-layer exception types.
sealed class Failure {
  const Failure(this.message);

  final String message;
}

final class ServerFailure extends Failure {
  const ServerFailure(super.message, {this.statusCode, this.retryAfterSeconds});

  final int? statusCode;
  final int? retryAfterSeconds;
}

final class NetworkFailure extends Failure {
  const NetworkFailure(super.message);
}

final class TimeoutFailure extends Failure {
  const TimeoutFailure(super.message);
}

final class ValidationFailure extends Failure {
  const ValidationFailure(super.message);
}

final class UnauthorizedFailure extends Failure {
  const UnauthorizedFailure(super.message, {this.statusCode});

  final int? statusCode;
}

final class CacheFailure extends Failure {
  const CacheFailure(super.message);
}

final class UnknownFailure extends Failure {
  const UnknownFailure(super.message);
}

/// Maps a data-layer [AppException] to a presentation-layer [Failure].
Failure mapExceptionToFailure(AppException exception) {
  return switch (exception) {
    ServerException(:final message, :final statusCode, :final retryAfterSeconds) =>
      ServerFailure(message, statusCode: statusCode, retryAfterSeconds: retryAfterSeconds),
    NetworkException(:final message) => NetworkFailure(message),
    RequestTimeoutException(:final message) => TimeoutFailure(message),
    ValidationException(:final message) => ValidationFailure(message),
    UnauthorizedException(:final message, :final statusCode) =>
      UnauthorizedFailure(message, statusCode: statusCode),
    CacheException(:final message) => CacheFailure(message),
    UnknownException(:final message) => UnknownFailure(message),
  };
}
