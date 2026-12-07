import 'package:dio/dio.dart';

import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';

/// Talks to the real Account Deletion API (see [ApiEndpoints.accountDelete]).
/// Abstracted so tests can supply a fake instead of hitting the network.
///
/// Both calls succeed only on a `{"success": true}` body. Anything else,
/// including an HTTP 200 with `"success": false` or a body that isn't the
/// expected envelope, throws an `AppException`, so the app can never treat
/// an unconfirmed deletion as done.
abstract class AccountDeletionRemoteDataSource {
  /// `POST /account/delete/send-otp`: asks the backend to text an OTP to
  /// the signed-in user's registered mobile number.
  Future<void> sendOtp();

  /// `DELETE /account/delete` with `{"otp": otp, "confirm": true}`.
  /// Completes normally only when the backend confirms the deletion.
  Future<void> deleteAccount({required String otp});
}

class AccountDeletionRemoteDataSourceImpl
    implements AccountDeletionRemoteDataSource {
  AccountDeletionRemoteDataSourceImpl(this._client);

  /// The shared authenticated client: its `AuthInterceptor` attaches the
  /// bearer token, so nothing here touches the token. Request bodies are
  /// never logged (see `LoggingInterceptor`), so the OTP isn't either.
  final ApiClient _client;

  static final _accept = Options(headers: {'Accept': 'application/json'});
  static final _json = Options(
    headers: {'Accept': 'application/json'},
    contentType: Headers.jsonContentType,
  );

  @override
  Future<void> sendOtp() async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.accountDeleteSendOtp,
      options: _accept,
    );
    _requireSuccess(response.data);
  }

  @override
  Future<void> deleteAccount({required String otp}) async {
    final response = await _client.delete<dynamic>(
      ApiEndpoints.accountDelete,
      data: {'otp': otp, 'confirm': true},
      options: _json,
    );
    _requireSuccess(response.data);
  }

  static void _requireSuccess(Object? body) {
    if (body is Map && body['success'] == true) return;
    if (body is Map && body['success'] == false) {
      final message = body['message'];
      throw ServerException(
        message is String && message.trim().isNotEmpty
            ? message
            : 'The request could not be completed. Please try again.',
      );
    }
    throw const ServerException('The server returned an unexpected response.');
  }
}
