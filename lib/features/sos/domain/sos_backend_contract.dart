import '../../../core/error/exceptions.dart';

// Everything the SOS client assumes about the backend that the docs do NOT
// prove, kept in this one file. The documented parts (request bodies,
// success envelope, `SosAlert` fields) live in `SosRemoteDataSourceImpl`
// and `SosAlert.fromJson`.
//
// Source of the documented parts: docs/FCM-apis.txt APIs 10, 14-16 (marked
// PROPOSED, illustrative) and one live run recorded in the README
// (2026-10-24). Open questions: docs/SOS_AUDIT_V2.md, "Questions for the
// backend developer".
//
// Unknown, handled defensively here:
//  * Error bodies. Only the status code is used. The backend's `message` is
//    NEVER shown: every text below is fixed app text.
//  * 429 on trigger (rate limit): not documented. Treated as "not sent";
//    `retry_after` / `Retry-After` is used only when it parses as a small
//    positive number of seconds.
//  * A connection error is treated as "not sent" (the request never reached
//    the server); anything without a clear answer is "may have been sent".
//  * Location: the trigger accepts `latitude`/`longitude` or neither
//    ("nullable if location unavailable", API 10). There is no field for
//    accuracy, fix time or "location unavailable", so a missing location is
//    sent as omitted keys and nothing else.

/// Why an SOS was not confirmed.
enum SosFailureKind {
  /// No connection: the request never reached the server. Nobody alerted.
  offline,

  /// The server answered and refused it (4xx, invalid input). Nobody
  /// alerted.
  notSent,

  /// Rate limited (429). Nobody alerted by this request.
  rateLimited,

  /// 403: not allowed for this Safe Circle. Nobody alerted.
  forbidden,

  /// 401: the session is no longer valid. Nobody alerted.
  sessionExpired,

  /// Timeout, 5xx, an unreadable or unconfirmed response, or anything else:
  /// the server MAY have created the alert.
  mayHaveBeenSent,
}

class SosSendFailure {
  const SosSendFailure(this.kind, {this.retryAfterSeconds});

  final SosFailureKind kind;
  final int? retryAfterSeconds;

  bool get mayHaveBeenSent => kind == SosFailureKind.mayHaveBeenSent;

  /// Fixed heading for the failed screen.
  String get title => switch (kind) {
    SosFailureKind.offline => "You're offline. Your alert was not sent",
    SosFailureKind.mayHaveBeenSent => 'Your alert may not have been sent',
    _ => 'Your alert was not sent',
  };

  /// Fixed explanation for the failed screen. Never server text.
  String get message => switch (kind) {
    SosFailureKind.offline =>
      "EYYE24 couldn't reach the server, so nobody was alerted. Check your "
          'mobile data or Wi-Fi, then send again.',
    SosFailureKind.notSent =>
      'The server refused this alert, so nobody was alerted. Send again, or '
          'edit the alert first.',
    SosFailureKind.rateLimited =>
      'Too many alerts were sent in a short time, so the server refused '
          'this one. Nobody was alerted by it. '
          '${_waitText(retryAfterSeconds)}',
    SosFailureKind.forbidden =>
      "You can't send alerts to this Safe Circle right now. Check that you "
          'are still an active member, or choose another circle.',
    SosFailureKind.sessionExpired =>
      'Your session has expired. Sign in again, then send the alert.',
    SosFailureKind.mayHaveBeenSent =>
      "The server didn't confirm your alert. It may still have received it.",
  };
}

String _waitText(int? seconds) => seconds != null
    ? 'Try again in $seconds seconds.'
    : 'Wait a moment, then try again.';

/// A usable `retry_after`: 1 to 3600 seconds, otherwise ignored.
int? _sanitizedRetryAfter(int? seconds) =>
    seconds != null && seconds > 0 && seconds <= 3600 ? seconds : null;

/// Maps an error from `SosRemoteDataSource.trigger` to an outcome.
SosSendFailure classifySosSendFailure(Object error) {
  return switch (error) {
    NetworkException() => const SosSendFailure(SosFailureKind.offline),
    RequestTimeoutException() => const SosSendFailure(
      SosFailureKind.mayHaveBeenSent,
    ),
    UnauthorizedException(statusCode: 401) => const SosSendFailure(
      SosFailureKind.sessionExpired,
    ),
    UnauthorizedException() => const SosSendFailure(SosFailureKind.forbidden),
    ValidationException() => const SosSendFailure(SosFailureKind.notSent),
    ArgumentError() => const SosSendFailure(SosFailureKind.notSent),
    ServerException(statusCode: 429, :final retryAfterSeconds) =>
      SosSendFailure(
        SosFailureKind.rateLimited,
        retryAfterSeconds: _sanitizedRetryAfter(retryAfterSeconds),
      ),
    ServerException(:final statusCode?)
        when statusCode >= 400 && statusCode < 500 =>
      const SosSendFailure(SosFailureKind.notSent),
    _ => const SosSendFailure(SosFailureKind.mayHaveBeenSent),
  };
}

/// Whether [error] means the bearer token was rejected (401). A 403 is a
/// permission answer and must not sign the user out.
bool isSosSessionExpired(Object error) =>
    error is UnauthorizedException && error.statusCode == 401;

/// Fixed text for a failed details / acknowledge / resolve call. Never the
/// backend's own message.
String describeSosAlertError(Object error, {required String fallback}) {
  return switch (error) {
    NetworkException() =>
      'Unable to connect. Check your internet connection and try again.',
    RequestTimeoutException() =>
      'The server took too long to answer. Try again.',
    UnauthorizedException(statusCode: 401) =>
      'Your session has expired. Please sign in again.',
    UnauthorizedException() =>
      "You don't have permission to do this for this Safe Circle.",
    ServerException(statusCode: 404) => 'This SOS alert could not be found.',
    ServerException(statusCode: 409) => 'This SOS alert is no longer active.',
    ServerException(statusCode: 429, :final retryAfterSeconds) =>
      'Too many requests. ${_waitText(_sanitizedRetryAfter(retryAfterSeconds))}',
    ServerException(:final statusCode?) when statusCode >= 500 =>
      'Our server is having trouble right now. Please try again in a moment.',
    _ => fallback,
  };
}
