/// In-memory UI state for the Mobile Number → OTP form/request steps.
///
/// This only holds form/request status (loading, errors, cooldown) - the
/// actual session (access token, user) lives in [AuthSessionState] /
/// secure storage once OTP verification succeeds.
class AuthFlowState {
  const AuthFlowState({
    this.countryCode = '+91',
    this.mobileNumber = '',
    this.isRequestingOtp = false,
    this.requestError,
    this.otpRequested = false,
    this.isVerifyingOtp = false,
    this.otpError,
    this.resendCooldownSeconds = 0,
    this.otpExpiresInSeconds = 0,
  });

  final String countryCode;
  final String mobileNumber;

  final bool isRequestingOtp;
  final String? requestError;

  final bool otpRequested;
  final bool isVerifyingOtp;
  final String? otpError;
  final int resendCooldownSeconds;

  /// Countdown from the server's `expires_in`. Display only: the backend
  /// still decides whether a submitted code has expired.
  final int otpExpiresInSeconds;

  bool get canResend => otpRequested && resendCooldownSeconds <= 0;

  bool get isOtpExpired => otpRequested && otpExpiresInSeconds <= 0;

  AuthFlowState copyWith({
    String? countryCode,
    String? mobileNumber,
    bool? isRequestingOtp,
    String? requestError,
    bool clearRequestError = false,
    bool? otpRequested,
    bool? isVerifyingOtp,
    String? otpError,
    bool clearOtpError = false,
    int? resendCooldownSeconds,
    int? otpExpiresInSeconds,
  }) {
    return AuthFlowState(
      countryCode: countryCode ?? this.countryCode,
      mobileNumber: mobileNumber ?? this.mobileNumber,
      isRequestingOtp: isRequestingOtp ?? this.isRequestingOtp,
      requestError: clearRequestError
          ? null
          : (requestError ?? this.requestError),
      otpRequested: otpRequested ?? this.otpRequested,
      isVerifyingOtp: isVerifyingOtp ?? this.isVerifyingOtp,
      otpError: clearOtpError ? null : (otpError ?? this.otpError),
      resendCooldownSeconds:
          resendCooldownSeconds ?? this.resendCooldownSeconds,
      otpExpiresInSeconds: otpExpiresInSeconds ?? this.otpExpiresInSeconds,
    );
  }
}
