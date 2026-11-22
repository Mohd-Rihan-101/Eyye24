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

  /// Asks Laravel for JSON errors instead of an HTML/redirect response.
  static final _json = Options(headers: {'Accept': 'application/json'});

  /// Any `otp` field in the response is deliberately never read: the code
  /// must come from the SMS, not from this API.
  @override
  Future<SendOtpResult> sendOtp(String mobile) async {
    final response = await _client.post<Map<String, dynamic>>(
      ApiEndpoints.sendOtp,
      data: {'mobile': mobile},
      options: _json,
    );
    return SendOtpResult.fromJson(_unwrapOtpResponse(response));
  }

  @override
  Future<SendOtpResult> resendOtp(String mobile) async {
    final response = await _client.post<Map<String, dynamic>>(
      ApiEndpoints.resendOtp,
      data: {'mobile': mobile},
      options: _json,
    );
    return SendOtpResult.fromJson(_unwrapOtpResponse(response));
  }

  @override
  Future<VerifyOtpResult> verifyOtp({
    required String mobile,
    required String otp,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      ApiEndpoints.verifyOtp,
      data: {'mobile': mobile, 'otp': otp},
      options: _json,
    );
    return VerifyOtpResult.fromJson(_unwrapOtpResponse(response));
  }

  @override
  Future<MeResult> fetchMe() async {
    final response = await _client.get<Map<String, dynamic>>(
      ApiEndpoints.me,
      options: _json,
    );
    return MeResult.fromJson(_unwrap(response));
  }

  @override
  Future<void> logout() async {
    await _client.post<dynamic>(ApiEndpoints.logout, options: _json);
  }

  /// The doc's success examples wrap the payload in `{"data": {...}}`;
  /// unwrap it, falling back to the raw body if a future endpoint doesn't.
  /// An HTTP 200 carrying `"success": false` is still a failure.
  Map<String, dynamic> _unwrap(Response<Map<String, dynamic>> response) {
    final body = response.data;
    if (body == null) {
      throw const ServerException('The server returned an empty response.');
    }
    if (body['success'] == false) throw _rejected(body, response.statusCode);
    final data = body['data'];
    if (data is Map) return data.cast<String, dynamic>();
    return body;
  }

  /// Strict form of [_unwrap] for the OTP endpoints, whose contract is
  /// documented: anything but `"success": true` with a `data` object fails,
  /// so an unexpected body can never advance the login flow.
  Map<String, dynamic> _unwrapOtpResponse(
    Response<Map<String, dynamic>> response,
  ) {
    final data = _unwrap(response);
    if (response.data?['success'] != true || response.data?['data'] is! Map) {
      throw const ServerException(
        'The server returned an unexpected response.',
      );
    }
    return data;
  }

  ServerException _rejected(Map<String, dynamic> body, int? statusCode) {
    final message = body['message'];
    return ServerException(
      message is String && message.trim().isNotEmpty
          ? message
          : 'The request could not be completed. Please try again.',
      statusCode: statusCode,
    );
  }
}
