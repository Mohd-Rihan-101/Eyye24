import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/auth_user.dart';
import 'auth_error_mapper.dart';
import 'auth_flow_state.dart';
import 'auth_providers.dart';
import 'auth_session_controller.dart';

/// Client-side format check only - not a confirmed backend validation rule.
///
/// PROPOSAL: exactly 10 digits for +91 (common India mobile format), a
/// looser 7-15 digit range for any other country code. The client has not
/// confirmed exact validation rules for non-India numbers.
String? validateMobileNumber(String countryCode, String number) {
  final digitsOnly = number.replaceAll(RegExp(r'\D'), '');
  if (digitsOnly.isEmpty) return 'Enter your mobile number';
  if (countryCode == '+91') {
    if (digitsOnly.length != 10) return 'Enter a valid 10-digit number';
  } else {
    if (digitsOnly.length < 7 || digitsOnly.length > 15) {
      return 'Enter a valid mobile number';
    }
  }
  return null;
}

/// Drives the Mobile Number -> OTP Verification steps against the real
/// OTP Authentication API (see [AuthRepository]). Screens depend on this
/// controller, not on the repository directly.
class AuthFlowController extends Notifier<AuthFlowState> {
  Timer? _cooldownTimer;

  @override
  AuthFlowState build() {
    ref.onDispose(() => _cooldownTimer?.cancel());
    return const AuthFlowState();
  }

  void updateCountryCode(String code) {
    state = state.copyWith(countryCode: code);
  }

  void updateMobileNumber(String number) {
    state = state.copyWith(mobileNumber: number, clearRequestError: true);
  }

  /// The mobile number in the E.164 format the API requires, e.g.
  /// `+919876543210`. The country-code selector already yields the `+NN`
  /// prefix and the field only accepts digits, so this is just
  /// concatenation - no separate conversion step is needed.
  String get e164Mobile => '${state.countryCode}${state.mobileNumber}';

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

    state = state.copyWith(isRequestingOtp: true, clearRequestError: true);
    try {
      final result = await ref.read(authRepositoryProvider).sendOtp(e164Mobile);
      state = state.copyWith(
        isRequestingOtp: false,
        otpRequested: true,
        clearOtpError: true,
      );
      _startResendCooldown(result.resendAfter);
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
    if (!state.canResend) return false;
    state = state.copyWith(isRequestingOtp: true, clearRequestError: true);
    try {
      final result = await ref
          .read(authRepositoryProvider)
          .resendOtp(e164Mobile);
      state = state.copyWith(isRequestingOtp: false, clearOtpError: true);
      _startResendCooldown(result.resendAfter);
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
      state = state.copyWith(isVerifyingOtp: false, clearOtpError: true);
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
          fallback: 'Invalid or expired OTP. Please try again.',
        ),
      );
      return null;
    }
  }

  void _startResendCooldown(int seconds) {
    _cooldownTimer?.cancel();
    state = state.copyWith(resendCooldownSeconds: seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final remaining = state.resendCooldownSeconds - 1;
      if (remaining <= 0) {
        timer.cancel();
        state = state.copyWith(resendCooldownSeconds: 0);
      } else {
        state = state.copyWith(resendCooldownSeconds: remaining);
      }
    });
  }
}

final authFlowProvider = NotifierProvider<AuthFlowController, AuthFlowState>(
  AuthFlowController.new,
);
