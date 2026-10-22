import '../../../../core/error/exceptions.dart';

/// Turns a caught error from the auth repository into user-facing text.
///
/// Each failure category gets its own message so the user (and anyone
/// reading a bug report) can tell them apart — a connection that never
/// completed is not the same as the server answering with an error:
///
///  * connection error  -> "Unable to connect…"
///  * connect/receive timeout -> "The connection timed out…"
///  * 422 -> the backend's validation message
///  * 429 -> the backend's rate-limit message plus its `retry_after`
///  * 5xx -> "server is having trouble…" (raw "Server Error" bodies aren't
///    useful to show)
///  * 401/403 -> the backend's authentication/account message
///
/// Prefers the backend's own `message` (already extracted onto
/// [AppException.message] by `mapDioException`) when it's the most accurate
/// description; falls back to [fallback] when the backend gave none.
String describeAuthError(Object error, {required String fallback}) {
  if (error is RequestTimeoutException) {
    return 'The connection timed out. Please check your internet connection '
        'and try again.';
  }
  if (error is NetworkException) {
    return 'Unable to connect. Please check your internet connection and '
        'try again.';
  }
  if (error is ServerException) {
    final status = error.statusCode;
    if (status == 429) {
      final backendMessage = error.message.trim();
      final wait = error.retryAfterSeconds;
      if (backendMessage.isEmpty) {
        return wait != null && wait > 0
            ? 'Too many attempts. Please try again in $wait seconds.'
            : 'Too many attempts. Please wait before trying again.';
      }
      // The backend's message already explains the limit; only add the
      // server's wait time, and never repeat it if the message states it.
      return wait != null && wait > 0 && !backendMessage.contains('$wait')
          ? '$backendMessage Try again in $wait seconds.'
          : backendMessage;
    }
    if (status != null && status >= 500) {
      return 'Our server is having trouble right now. Please try again in a '
          'moment.';
    }
    return error.message.trim().isNotEmpty ? error.message : fallback;
  }
  if (error is ValidationException) {
    return error.message.trim().isNotEmpty ? error.message : fallback;
  }
  if (error is UnauthorizedException) {
    return error.message.trim().isNotEmpty ? error.message : fallback;
  }
  return fallback;
}
