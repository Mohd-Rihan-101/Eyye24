import 'package:dio/dio.dart';

import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../domain/safety_check.dart';

/// `POST /families/{id}/safety-check` (FCM-apis.txt API 12, Postman
/// collection "Submit Safety Check").
///
/// PROPOSED contract: request `{"status": "safe" | "need_help"}` and an
/// illustrative `201`. Only reachable when `EYYE24_SAFETY_CHECK_API` is on
/// (`safetyCheckRemoteDataSourceProvider`), and no screen calls it yet.
///
/// Throws the usual `AppException`s. Never retried automatically: it is a
/// POST and the backend has not said a repeat is harmless.
abstract class SafetyCheckRemoteDataSource {
  Future<SafetyCheckIn> submit({
    required String familyId,
    required SafetyCheckStatus status,
  });
}

class SafetyCheckRemoteDataSourceImpl implements SafetyCheckRemoteDataSource {
  SafetyCheckRemoteDataSourceImpl(this._client);

  /// The shared authenticated client — its `AuthInterceptor` attaches the
  /// bearer token, so nothing here touches it.
  final ApiClient _client;

  static final _json = Options(headers: {'Accept': 'application/json'});

  @override
  Future<SafetyCheckIn> submit({
    required String familyId,
    required SafetyCheckStatus status,
  }) async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.familySafetyCheck(familyId),
      data: {'status': status.wireValue},
      options: _json,
    );

    final data = _envelope(response.data)['data'];
    if (data is! Map) throw _unexpected();
    final SafetyCheckIn checkIn;
    try {
      checkIn = SafetyCheckIn.fromJson(data.cast<String, dynamic>());
    } on FormatException {
      throw _unexpected();
    }
    // A response for another family or another status is not a
    // confirmation of this check-in.
    if (checkIn.familyId != familyId || checkIn.status != status) {
      throw _unexpected();
    }
    return checkIn;
  }

  /// The `{success, message, data}` envelope. A non-JSON body or
  /// `success: false` is an error.
  Map<String, dynamic> _envelope(Object? body) {
    if (body is! Map) throw _unexpected();
    if (body['success'] == false) {
      final message = body['message'];
      throw ServerException(
        message is String && message.trim().isNotEmpty
            ? message
            : 'The server could not complete the request.',
      );
    }
    return body.cast<String, dynamic>();
  }

  static ServerException _unexpected() =>
      const ServerException('The server returned an unexpected response.');
}
