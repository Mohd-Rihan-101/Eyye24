import '../error/exceptions.dart';

/// Bounded retry for background requests the user didn't trigger directly
/// (e.g. registering this device for push notifications).
///
/// Only failures that a later attempt can fix are retried:
///  * the server was unreachable (`NetworkException`) — nothing was sent;
///  * `429` — the request was rejected, not processed. The server's
///    `retry_after` / `Retry-After` is honoured; if it asks for longer than
///    [maxDelay], the request is not retried at all (the next app start or
///    token refresh tries again instead);
///  * for [idempotent] requests only: timeouts and `502`/`503`/`504`, where
///    the server may have processed the request — repeating a non-idempotent
///    one could create a duplicate.
///
/// `401`/`403`/`404`/`409`/`422` and every other error are returned at once.
class RetryPolicy {
  const RetryPolicy({
    this.maxAttempts = 3,
    this.baseDelay = const Duration(seconds: 2),
    this.maxDelay = const Duration(seconds: 30),
    Future<void> Function(Duration delay)? sleep,
    // ignore: prefer_initializing_formals
  }) : _sleep = sleep;

  /// Total attempts, including the first.
  final int maxAttempts;

  /// Delay before the 2nd attempt; doubled for each one after that.
  final Duration baseDelay;

  /// Longest single wait, including a server-requested one.
  final Duration maxDelay;

  final Future<void> Function(Duration delay)? _sleep;

  Future<T> run<T>(
    Future<T> Function() request, {
    required bool idempotent,
  }) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await request();
      } catch (error) {
        if (attempt >= maxAttempts) rethrow;
        final delay = delayBeforeRetry(
          error,
          attempt: attempt,
          idempotent: idempotent,
        );
        if (delay == null) rethrow;
        await (_sleep ?? Future<void>.delayed)(delay);
      }
    }
  }

  /// How long to wait before retrying after [error] on attempt number
  /// [attempt] (1-based), or null when it must not be retried.
  Duration? delayBeforeRetry(
    Object error, {
    required int attempt,
    required bool idempotent,
  }) {
    final backoff = baseDelay * (1 << (attempt - 1));
    final capped = backoff > maxDelay ? maxDelay : backoff;
    return switch (error) {
      NetworkException() => capped,
      ServerException(statusCode: 429, :final retryAfterSeconds) =>
        retryAfterSeconds == null
            ? capped
            : (Duration(seconds: retryAfterSeconds) > maxDelay
                  ? null
                  : Duration(seconds: retryAfterSeconds)),
      RequestTimeoutException() when idempotent => capped,
      ServerException(statusCode: 502 || 503 || 504) when idempotent => capped,
      _ => null,
    };
  }
}
