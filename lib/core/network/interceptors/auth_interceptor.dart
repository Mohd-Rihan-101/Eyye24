import 'package:dio/dio.dart';

import '../../../features/auth/data/auth_local_storage.dart';
import '../api_endpoints.dart';

/// Attaches `Authorization: Bearer {access_token}` to every request except
/// the public OTP endpoints, so individual repositories never need to
/// duplicate this logic per call.
///
/// Never logs the token — see [AuthLocalStorage] for where it's stored.
class AuthInterceptor extends Interceptor {
  AuthInterceptor(this._localStorage);

  final AuthLocalStorage _localStorage;

  static const _publicPaths = {
    ApiEndpoints.sendOtp,
    ApiEndpoints.resendOtp,
    ApiEndpoints.verifyOtp,
  };

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (!_publicPaths.contains(options.path)) {
      final token = await _localStorage.readAccessToken();
      if (token != null && token.isNotEmpty) {
        final tokenType = await _localStorage.readTokenType() ?? 'Bearer';
        options.headers['Authorization'] = '$tokenType $token';
      }
    }
    handler.next(options);
  }
}
