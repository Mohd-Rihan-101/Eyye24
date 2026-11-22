import 'dart:async';
import 'dart:math' show max;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../domain/auth_user.dart';
import 'auth_error_mapper.dart';
import 'auth_flow_state.dart';
import 'auth_providers.dart';
import 'auth_session_controller.dart';

/// Client-side format check only - not a confirmed backend validation rule.
///
/// PROPOSAL: exactly 10 digits starting 6-9 for +91 (India mobile format), a
/// looser range for any other country code, capped so the full number stays
/// within E.164's 15 digits. A leading 0 is a national trunk prefix, which
/// E.164 does not allow. The client has not confirmed exact validation rules
/// for non-India numbers.
String? validateMobileNumber(String countryCode, String number) {
  final digitsOnly = number.replaceAll(RegExp(r'\D'), '');
  if (digitsOnly.isEmpty) return 'Enter your mobile number';
  if (digitsOnly.startsWith('0')) return 'Enter the number without the leading 0';
  if (countryCode == '+91') {
    if (digitsOnly.length != 10) return 'Enter a valid 10-digit number';
    if (!RegExp(r'^[6-9]').hasMatch(digitsOnly)) {
      return 'Enter a valid mobile number';
    }
  } else {
    final maxDigits = 15 - (countryCode.length - 1);
    if (digitsOnly.length < 7 || digitsOnly.length > maxDigits) {
      return 'Enter a valid mobile number';
    }
  }
  return null;
}

/// Wait applied after a 429 that gave no `retry_after`, so Resend can't be
/// re-enabled straight away.
const _rateLimitFallbackSeconds = 60;

/// Drives the Mobile Number -> OTP Verification steps against the real
/// OTP Authentication API (see [AuthRepository]). Screens depend on this
/// controller, not on the repository directly.
class AuthFlowController extends Notifier<AuthFlowState> {
  Timer? _countdownTimer;

  /// The number the latest OTP went to, so its cooldown isn't applied to a
  /// different number. Held in memory only.
  String? _otpSentTo;

  @override
  AuthFlowState build() {
    ref.onDispose(() => _countdownTimer?.cancel());
    return const AuthFlowState();
  }

  void updateCountryCode(String code) {
    state = state.copyWith(countryCode: code, clearRequestError: true);
  }

  void updateMobileNumber(String number) {
    state = state.copyWith(mobileNumber: number, clearRequestError: true);
  }

  /// Leaving the OTP step: its errors shouldn't reappear on Login.
  void clearOtpStepErrors() {
    state = state.copyWith(clearRequestError: true, clearOtpError: true);
  }

  /// The mobile number in the E.164 format the API requires, e.g.
  /// `+919876543210`. The country-code selector already yields the `+NN`
  /// prefix and the field only accepts digits, so this is just
  /// concatenation - no separate conversion step is needed.
  String get e164Mobile => '${state.countryCode}${state.mobileNumber}';

  /// Returns true when the user should continue to OTP entry. Coming back
  /// from OTP entry to the same number during its cooldown returns true
  /// without calling the API: the code already sent is still the one to use.
  Future<bool> requestOtp() async {
    if (state.isRequestingOtp || state.isVerifyingOtp) return false;
    final validationError = validateMobileNumber(
      state.countryCode,
      state.mobileNumber,
    );
    if (validationError != null) {
      state = state.copyWith(requestError: validationError);
      return false;
    }
    if (_otpSentTo == e164Mobile && state.resendCooldownSeconds > 0) {
      return true;
    }

    state = state.copyWith(isRequestingOtp: true, clearRequestError: true);
    try {
      final mobile = e164Mobile;
      final result = await ref.read(authRepositoryProvider).sendOtp(mobile);
      _otpSentTo = mobile;
      state = state.copyWith(
        isRequestingOtp: false,
        otpRequested: true,
        clearOtpError: true,
      );
      _startCountdown(
        resendAfter: result.resendAfter,
        expiresIn: result.expiresIn,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        isRequestingOtp: false,
        requestError: describeAuthError(
          e,
          fallback: 'Something went wrong. Please try again.',
        ),
      );
      return false;
    }
  }

  Future<bool> resendOtp() async {
    if (!state.canResend || state.isRequestingOtp || state.isVerifyingOtp) {
      return false;
    }
    state = state.copyWith(isRequestingOtp: true, clearRequestError: true);
    try {
      final result = await ref
          .read(authRepositoryProvider)
          .resendOtp(e164Mobile);
      state = state.copyWith(isRequestingOtp: false, clearOtpError: true);
      _startCountdown(
        resendAfter: result.resendAfter,
        expiresIn: result.expiresIn,
      );
      return true;
    } catch (e) {
      if (e is ServerException && e.statusCode == 429) {
        _startCountdown(
          resendAfter: e.retryAfterSeconds ?? _rateLimitFallbackSeconds,
        );
      }
      state = state.copyWith(
        isRequestingOtp: false,
        requestError: describeAuthError(
          e,
          fallback: 'Something went wrong. Please try again.',
        ),
      );
      return false;
    }
  }

  /// Verifies [code] against the real API. Returns the verified result
  /// (access token already stored, session already marked authenticated)
  /// on success, or null on failure with [AuthFlowState.otpError] set.
  ///
  /// There is no hardcoded/fallback OTP here - the backend is the sole
  /// authority on whether [code] is correct.
  Future<VerifyOtpResult?> verifyOtp(String code) async {
    if (state.isVerifyingOtp || state.isRequestingOtp) return null;
    state = state.copyWith(isVerifyingOtp: true, clearOtpError: true);
    try {
      final result = await ref
          .read(authRepositoryProvider)
          .verifyOtp(mobileE164: e164Mobile, otp: code);
      // The code is spent: a later login must send a fresh one, even inside
      // this code's cooldown.
      _countdownTimer?.cancel();
      _otpSentTo = null;
      state = AuthFlowState(
        countryCode: state.countryCode,
        mobileNumber: state.mobileNumber,
      );
      ref
          .read(authSessionProvider.notifier)
          .setAuthenticated(
            user: result.user,
            isProfileComplete: result.isProfileComplete,
          );
      return result;
    } catch (e) {
      state = state.copyWith(
        isVerifyingOtp: false,
        otpError: describeAuthError(
          e,
          fallback: 'Could not verify the OTP. Please try again.',
        ),
      );
      return null;
    }
  }

  /// Runs the resend cooldown and the OTP expiry on one timer. Omitting
  /// [expiresIn] leaves the current expiry running (e.g. a rate-limited
  /// resend didn't issue a new code).
  void _startCountdown({required int resendAfter, int? expiresIn}) {
    _countdownTimer?.cancel();
    state = state.copyWith(
      resendCooldownSeconds: resendAfter,
      otpExpiresInSeconds: expiresIn,
    );
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final resend = max(state.resendCooldownSeconds - 1, 0);
      final expiry = max(state.otpExpiresInSeconds - 1, 0);
      state = state.copyWith(
        resendCooldownSeconds: resend,
        otpExpiresInSeconds: expiry,
      );
      if (resend == 0 && expiry == 0) timer.cancel();
    });
  }
}

final authFlowProvider = NotifierProvider<AuthFlowController, AuthFlowState>(
  AuthFlowController.new,
);
