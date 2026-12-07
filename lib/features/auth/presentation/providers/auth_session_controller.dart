import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../domain/auth_user.dart';
import 'auth_error_mapper.dart';
import 'auth_providers.dart';
import 'auth_session_state.dart';
import 'logout_hooks.dart';

/// Owns the app-wide authenticated-session state: startup restoration,
/// the currently authenticated user (if any), and logout.
///
/// This is the single source of truth the router's redirect guard and
/// Splash/Home/Profile screens read from — no screen calls
/// `AuthRepository`/secure storage directly.
class AuthSessionController extends Notifier<AuthSessionState> {
  @override
  AuthSessionState build() => const AuthSessionState();

  /// Called once on app startup (from Splash). Checks for a stored token
  /// and, if present, validates it against `GET /me`.
  Future<void> restore() async {
    final repository = ref.read(authRepositoryProvider);
    state = state.copyWith(
      status: AuthSessionStatus.restoring,
      clearError: true,
    );

    final hasToken = await repository.hasStoredSession();
    if (!hasToken) {
      state = const AuthSessionState(status: AuthSessionStatus.unauthenticated);
      return;
    }

    try {
      final me = await repository.fetchMe();
      state = AuthSessionState(
        status: AuthSessionStatus.authenticated,
        user: me.user,
        isProfileComplete: me.isProfileComplete,
      );
    } on UnauthorizedException catch (e) {
      // 401: token invalid/expired. 403: forbidden/account status — either
      // way the server rejects this session, so clear it and go to Login,
      // surfacing a 403's account-status message when the backend gave one.
      await repository.clearSession();
      state = AuthSessionState(
        status: AuthSessionStatus.unauthenticated,
        error: e.statusCode == 403 ? e.message : null,
      );
    } catch (e) {
      // Network/server error: do NOT delete a possibly-valid token. Let the
      // caller (Splash) offer a retry instead of trapping in a loading loop.
      state = state.copyWith(
        status: AuthSessionStatus.restoreFailed,
        error: describeAuthError(
          e,
          fallback: 'Could not verify your session. Please try again.',
        ),
      );
    }
  }

  /// Called right after a successful OTP verification — the verify-otp
  /// response already includes the user + profile-complete flag, so no
  /// extra `/me` round trip is needed.
  void setAuthenticated({required AuthUser user, required bool isProfileComplete}) {
    state = AuthSessionState(
      status: AuthSessionStatus.authenticated,
      user: user,
      isProfileComplete: isProfileComplete,
    );
  }

  /// Re-reads the current user from the existing `GET /me` and replaces the
  /// in-memory session with the backend's answer (e.g. after a profile
  /// save). The backend's `is_profile_complete` is authoritative — it is
  /// never set locally. Errors propagate to the caller unchanged.
  Future<MeResult> refreshCurrentUser() async {
    final me = await ref.read(authRepositoryProvider).fetchMe();
    state = AuthSessionState(
      status: AuthSessionStatus.authenticated,
      user: me.user,
      isProfileComplete: me.isProfileComplete,
    );
    return me;
  }

  /// The server rejected the stored token (401) mid-session: clear it and
  /// mark the session unauthenticated — the same outcome [restore] gives a
  /// rejected token at startup.
  Future<void> expireSession() async {
    await ref.read(authRepositoryProvider).clearSession();
    state = const AuthSessionState(status: AuthSessionStatus.unauthenticated);
  }

  Future<void> logout() async {
    final repository = ref.read(authRepositoryProvider);
    // Must run before the logout request: these need the bearer token that
    // request invalidates (e.g. detaching this device's push token).
    await ref.read(logoutHooksProvider).runAll();
    await repository.logout();
    state = const AuthSessionState(status: AuthSessionStatus.unauthenticated);
  }

  /// Ends the session after the backend has CONFIRMED the account was
  /// deleted. Never call it for anything else.
  ///
  /// Like [logout], it first runs the pre-logout hooks (stop location
  /// tracking, drop this user's queued locations, detach push), so nothing
  /// keeps running for the deleted account. Unlike [logout], it sends no
  /// logout request: the account, and with it the token, is already gone.
  Future<void> signOutAfterAccountDeletion() async {
    await ref.read(logoutHooksProvider).runAll();
    try {
      await ref.read(authRepositoryProvider).clearSession();
    } finally {
      // The account no longer exists: the app is signed out even if the
      // local token could not be removed (the server rejects it anyway).
      state = const AuthSessionState(status: AuthSessionStatus.unauthenticated);
    }
  }
}

final authSessionProvider =
    NotifierProvider<AuthSessionController, AuthSessionState>(
      AuthSessionController.new,
    );
