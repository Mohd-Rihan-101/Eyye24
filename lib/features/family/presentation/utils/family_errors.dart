import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_error_mapper.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';

/// A 401 means the stored token is no longer valid: clear the session (the
/// router then returns to Login). A 403 is a permission answer and leaves
/// the session alone. Returns whether the session was cleared.
Future<bool> expireFamilySessionIfUnauthenticated(
  Ref ref,
  Object error,
) async {
  if (error is! UnauthorizedException || error.statusCode != 401) {
    return false;
  }
  try {
    await ref.read(authSessionProvider.notifier).expireSession();
    return true;
  } catch (_) {
    return false;
  }
}

/// The HTTP status behind [error], when the backend answered.
int? familyErrorStatus(Object error) => switch (error) {
  ServerException(:final statusCode) => statusCode,
  UnauthorizedException(:final statusCode) => statusCode,
  ValidationException() => 422,
  _ => null,
};

/// Whether [error] carries only `mapDioException`'s generic text, i.e. the
/// backend sent no `message` of its own.
bool hasNoBackendMessage(Object error) {
  final message = error is AppException ? error.message.trim() : '';
  return message.isEmpty ||
      message == 'The server returned an unexpected response.' ||
      message == 'You are not authorized to perform this action.' ||
      message == 'Invalid request.';
}

/// The client could not tell whether the backend processed the request (no
/// response, an unreadable one, or a server error).
bool isFamilyOutcomeUnknown(Object error) =>
    error is RequestTimeoutException ||
    error is NetworkException ||
    error is UnknownException ||
    (error is ServerException &&
        (error.statusCode == null || error.statusCode! >= 500));

/// [describeAuthError], preferring [statusDefaults] for a documented status
/// (403, 404, 409, 410, ...) when the backend sent no message of its own.
String describeFamilyError(
  Object error, {
  required String fallback,
  Map<int, String> statusDefaults = const {},
}) {
  if (hasNoBackendMessage(error)) {
    final specific = statusDefaults[familyErrorStatus(error)];
    if (specific != null) return specific;
  }
  return describeAuthError(error, fallback: fallback);
}

/// One Safe Circle per user (docs/ONE_TAP_SOS_AND_SINGLE_CIRCLE.md).
const String oneCircleLimitMessage =
    'You already have a Safe Circle. You can add members to it.';

/// The backend refused a create without a message of its own.
const String createRefusedMessage =
    "You can't create a Safe Circle right now.";
