import '../../../core/error/exceptions.dart';
import '../domain/auth_user.dart';
import 'auth_local_storage.dart';
import 'auth_remote_data_source.dart';

/// Single entry point the presentation layer uses for authentication and
/// session storage — screens/controllers never call [AuthRemoteDataSource]
/// or [AuthLocalStorage] directly.
class AuthRepository {
  AuthRepository({
    required AuthRemoteDataSource remote,
    required AuthLocalStorage local,
    // ignore: prefer_initializing_formals
  }) : _remote = remote,
       // ignore: prefer_initializing_formals
       _local = local;

  final AuthRemoteDataSource _remote;
  final AuthLocalStorage _local;

  Future<SendOtpResult> sendOtp(String mobileE164) => _remote.sendOtp(mobileE164);

  Future<SendOtpResult> resendOtp(String mobileE164) =>
      _remote.resendOtp(mobileE164);

  /// Verifies the OTP and, on success, stores the returned access token. A
  /// response without a usable token fails here, before anything is stored,
  /// so it can never become a session.
  Future<VerifyOtpResult> verifyOtp({
    required String mobileE164,
    required String otp,
  }) async {
    final result = await _remote.verifyOtp(mobile: mobileE164, otp: otp);
    if (result.accessToken.trim().isEmpty) {
      throw const ServerException(
        'Login could not be completed. Please try again.',
      );
    }
    await _local.saveToken(
      accessToken: result.accessToken,
      tokenType: result.tokenType,
    );
    return result;
  }

  Future<bool> hasStoredSession() async =>
      (await _local.readAccessToken())?.isNotEmpty ?? false;

  Future<MeResult> fetchMe() => _remote.fetchMe();

  Future<void> clearSession() => _local.clear();

  /// Calls the real logout endpoint, then always clears the local session
  /// — including when the server already considers the token invalid
  /// (401), since in that case there is nothing left to log out of.
  Future<void> logout() async {
    try {
      await _remote.logout();
    } on UnauthorizedException {
      // Already unauthenticated server-side; fall through to local clear.
    } finally {
      await _local.clear();
    }
  }
}
