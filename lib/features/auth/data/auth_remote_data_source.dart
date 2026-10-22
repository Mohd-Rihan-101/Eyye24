import 'package:dio/dio.dart';

import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../domain/auth_user.dart';

/// Talks to the real OTP Authentication API. Abstracted so tests can supply
/// a fake instead of hitting the network.
abstract class AuthRemoteDataSource {
  /// mobile MUST already be in E.164 format (e.g. `+919876543210`).
  Future<SendOtpResult> sendOtp(String mobile);

  Future<SendOtpResult> resendOtp(String mobile);

  Future<VerifyOtpResult> verifyOtp({required String mobile, required String otp});

  Future<MeResult> fetchMe();

  Future<void> logout();
}

class AuthRemoteDataSourceImpl implements AuthRemoteDataSource {
  AuthRemoteDataSourceImpl(this._client);

  final ApiClient _client;

  @override
  Future<SendOtpResult> sendOtp(String mobile) async {
    final response = await _client.post<Map<String, dynamic>>(
      ApiEndpoints.sendOtp,
      data: {'mobile': mobile},
    );
    return SendOtpResult.fromJson(_unwrap(response));
  }

  @override
  Future<SendOtpResult> resendOtp(String mobile) async {
    final response = await _client.post<Map<String, dynamic>>(
      ApiEndpoints.resendOtp,
      data: {'mobile': mobile},
    );
    return SendOtpResult.fromJson(_unwrap(response));
  }

  @override
  Future<VerifyOtpResult> verifyOtp({
    required String mobile,
    required String otp,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      ApiEndpoints.verifyOtp,
      data: {'mobile': mobile, 'otp': otp},
    );
    return VerifyOtpResult.fromJson(_unwrap(response));
  }

  @override
  Future<MeResult> fetchMe() async {
    final response = await _client.get<Map<String, dynamic>>(ApiEndpoints.me);
    return MeResult.fromJson(_unwrap(response));
  }

  @override
  Future<void> logout() async {
    await _client.post<dynamic>(ApiEndpoints.logout);
  }

  /// The doc's success examples wrap the payload in `{"data": {...}}`;
  /// unwrap it, falling back to the raw body if a future endpoint doesn't.
  Map<String, dynamic> _unwrap(Response<Map<String, dynamic>> response) {
    final body = response.data;
    if (body == null) {
      throw const ServerException('The server returned an empty response.');
    }
    final data = body['data'];
    if (data is Map) return data.cast<String, dynamic>();
    return body;
  }
}
