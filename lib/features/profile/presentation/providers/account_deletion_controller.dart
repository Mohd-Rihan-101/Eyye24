import 'dart:async';
import 'dart:math' show max;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../auth/presentation/providers/auth_error_mapper.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../data/account_deletion_remote_data_source.dart';

/// Length of the account-deletion OTP (the backend's example code has six
/// digits, the same as the login OTP).
const accountDeletionOtpLength = 6;

/// Wait applied after a 429 that gave no `retry_after`, matching the login
/// OTP flow. The send-OTP API itself documents no cooldown.
const _rateLimitFallbackSeconds = 60;

/// Client-side check before the DELETE request is sent. Returns the message
/// to show, or null when [code] can be submitted.
String? validateAccountDeletionOtp(String code) {
  final trimmed = code.trim();
  if (trimmed.isEmpty) return 'Enter the verification code.';
  if (trimmed.length != accountDeletionOtpLength ||
      !RegExp(r'^\d+$').hasMatch(trimmed)) {
    return 'Enter the $accountDeletionOtpLength-digit verification code.';
  }
  return null;
}

/// Reuses the authenticated [authApiClientProvider]: no second Dio client,
/// no token handling here.
final accountDeletionRemoteDataSourceProvider =
    Provider<AccountDeletionRemoteDataSource>((ref) {
      return AccountDeletionRemoteDataSourceImpl(
        ref.watch(authApiClientProvider),
      );
    });

class AccountDeletionState {
  const AccountDeletionState({
    this.isSendingOtp = false,
    this.isDeleting = false,
    this.resendCooldownSeconds = 0,
    this.sendError,
    this.deleteError,
  });

  final bool isSendingOtp;
  final bool isDeleting;

  /// Seconds before another OTP may be requested. Only set after the server
  /// rate-limits a request (429); a successful send starts no cooldown,
  /// because the API documents none.
  final int resendCooldownSeconds;

  /// Why the last OTP request failed, ready to show.
  final String? sendError;

  /// Why the last deletion attempt failed (or the OTP is invalid).
  final String? deleteError;

  bool get isBusy => isSendingOtp || isDeleting;
  bool get canSendOtp => !isBusy && resendCooldownSeconds == 0;

  AccountDeletionState copyWith({
    bool? isSendingOtp,
    bool? isDeleting,
    int? resendCooldownSeconds,
    String? sendError,
    String? deleteError,
    bool clearSendError = false,
    bool clearDeleteError = false,
  }) => AccountDeletionState(
    isSendingOtp: isSendingOtp ?? this.isSendingOtp,
    isDeleting: isDeleting ?? this.isDeleting,
    resendCooldownSeconds: resendCooldownSeconds ?? this.resendCooldownSeconds,
    sendError: clearSendError ? null : sendError ?? this.sendError,
    deleteError: clearDeleteError ? null : deleteError ?? this.deleteError,
  );
}

/// Drives Delete Account: request an OTP, then delete the account with it.
///
/// The session is only ended after the backend confirms the deletion. A
/// wrong or expired OTP, a network failure, or any other error leaves the
/// user signed in with their token untouched. The OTP is passed straight
/// through and never stored.
class AccountDeletionController extends Notifier<AccountDeletionState> {
  Timer? _cooldownTimer;

  @override
  AccountDeletionState build() {
    // A different account signing in starts from a clean state.
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    ref.onDispose(() => _cooldownTimer?.cancel());
    return const AccountDeletionState();
  }

  int? get _userId => ref.read(authSessionProvider).user?.id;

  /// True when this result still belongs to the user who started it.
  bool _stillCurrent(int? userId) => ref.mounted && _userId == userId;

  /// Requests a deletion OTP for the signed-in user. Returns true when the
  /// backend accepted the request. Used for the first send and for Resend.
  Future<bool> sendOtp() async {
    if (!state.canSendOtp) return false;
    final userId = _userId;
    state = state.copyWith(
      isSendingOtp: true,
      clearSendError: true,
      clearDeleteError: true,
    );
    try {
      await ref.read(accountDeletionRemoteDataSourceProvider).sendOtp();
      if (!_stillCurrent(userId)) return false;
      state = state.copyWith(isSendingOtp: false);
      return true;
    } catch (e) {
      if (!_stillCurrent(userId)) return false;
      if (e is UnauthorizedException && e.statusCode == 401) {
        // The session is no longer valid; the router returns to Login.
        await ref.read(authSessionProvider.notifier).expireSession();
        return false;
      }
      if (e is ServerException && e.statusCode == 429) {
        _startCooldown(e.retryAfterSeconds ?? _rateLimitFallbackSeconds);
      }
      state = state.copyWith(
        isSendingOtp: false,
        sendError: describeAuthError(
          e,
          fallback: 'Could not send the verification code. Please try again.',
        ),
      );
      return false;
    }
  }

  /// Deletes the account with the OTP the user typed. Returns true only
  /// when the backend confirmed the deletion; the session has then already
  /// been cleared. On false, [AccountDeletionState.deleteError] says why
  /// and nothing has changed locally.
  Future<bool> deleteAccount(String code) async {
    if (state.isBusy) return false;
    final invalid = validateAccountDeletionOtp(code);
    if (invalid != null) {
      state = state.copyWith(deleteError: invalid);
      return false;
    }
    final userId = _userId;
    state = state.copyWith(
      isDeleting: true,
      clearDeleteError: true,
      clearSendError: true,
    );
    try {
      await ref
          .read(accountDeletionRemoteDataSourceProvider)
          .deleteAccount(otp: code.trim());
    } catch (e) {
      if (!_stillCurrent(userId)) return false;
      if (e is UnauthorizedException &&
          e.statusCode == 401 &&
          await _sessionRejected()) {
        await ref.read(authSessionProvider.notifier).expireSession();
        return false;
      }
      if (!_stillCurrent(userId)) return false;
      state = state.copyWith(
        isDeleting: false,
        deleteError: describeAuthError(
          e,
          fallback: 'Your account could not be deleted. Please try again.',
        ),
      );
      return false;
    }

    // Confirmed by the backend: only now is the session ended.
    try {
      await ref
          .read(authSessionProvider.notifier)
          .signOutAfterAccountDeletion();
    } catch (error, stackTrace) {
      AppLogger.error(
        'Clearing the session after account deletion failed.',
        error,
        stackTrace,
      );
    }
    return true;
  }

  /// A 401 from the DELETE could mean the token is invalid or that the
  /// backend rejects the OTP that way. Only a 401 from `GET /me` as well
  /// proves the session is gone, so a wrong code never signs the user out.
  Future<bool> _sessionRejected() async {
    try {
      await ref.read(authSessionProvider.notifier).refreshCurrentUser();
      return false;
    } on UnauthorizedException catch (e) {
      return e.statusCode == 401;
    } catch (_) {
      return false;
    }
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    if (seconds <= 0) return;
    state = state.copyWith(resendCooldownSeconds: seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final left = max(state.resendCooldownSeconds - 1, 0);
      state = state.copyWith(resendCooldownSeconds: left);
      if (left == 0) timer.cancel();
    });
  }
}

/// Auto-disposed: leaving the Delete Account screens drops any error,
/// cooldown or half-finished state.
final accountDeletionProvider =
    NotifierProvider.autoDispose<
      AccountDeletionController,
      AccountDeletionState
    >(AccountDeletionController.new);
