import '../../domain/auth_user.dart';

/// Lifecycle of the app's authentication session.
enum AuthSessionStatus {
  /// App just started; storage hasn't been checked yet.
  unknown,

  /// A stored token is being validated against `GET /me`.
  restoring,

  /// Valid session — [AuthSessionState.user] is populated.
  authenticated,

  /// No stored token, or the stored one was rejected (401) and cleared.
  unauthenticated,

  /// A token exists locally but the last restore attempt failed for a
  /// network/server reason (not 401) — the token is deliberately kept so a
  /// retry can succeed once connectivity returns.
  restoreFailed,
}

class AuthSessionState {
  const AuthSessionState({
    this.status = AuthSessionStatus.unknown,
    this.user,
    this.isProfileComplete = false,
    this.error,
  });

  final AuthSessionStatus status;
  final AuthUser? user;
  final bool isProfileComplete;
  final String? error;

  AuthSessionState copyWith({
    AuthSessionStatus? status,
    AuthUser? user,
    bool? isProfileComplete,
    String? error,
    bool clearError = false,
  }) {
    return AuthSessionState(
      status: status ?? this.status,
      user: user ?? this.user,
      isProfileComplete: isProfileComplete ?? this.isProfileComplete,
      error: clearError ? null : (error ?? this.error),
    );
  }
}
