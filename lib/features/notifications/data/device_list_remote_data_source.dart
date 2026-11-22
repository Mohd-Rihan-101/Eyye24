import 'package:dio/dio.dart';

import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../domain/registered_device.dart';

/// `GET /devices`: the signed-in user's registered push devices
/// (FCM-apis.txt API 2, Postman "List My Devices").
///
/// Separate from `DeviceTokenRemoteDataSource` on purpose: registration and
/// logout clean-up don't depend on it. Only reachable when
/// `EYYE24_DEVICE_LIST_API` is on (`deviceListRemoteDataSourceProvider`).
///
/// Throws the usual `AppException`s on failure.
abstract class DeviceListRemoteDataSource {
  Future<List<RegisteredDevice>> fetchDevices();
}

class DeviceListRemoteDataSourceImpl implements DeviceListRemoteDataSource {
  DeviceListRemoteDataSourceImpl(this._client);

  /// The shared authenticated client — its `AuthInterceptor` attaches the
  /// bearer token, so nothing here touches it. Response bodies are never
  /// logged (see `LoggingInterceptor`).
  final ApiClient _client;

  static final _json = Options(headers: {'Accept': 'application/json'});

  @override
  Future<List<RegisteredDevice>> fetchDevices() async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.devices,
      options: _json,
    );
    final data = _envelope(response.data)['data'];
    if (data is! List) throw _unexpected();
    try {
      return [
        for (final item in data)
          RegisteredDevice.fromJson((item as Map).cast<String, dynamic>()),
      ];
    } catch (_) {
      // A malformed item: report it rather than show a partial list.
      throw _unexpected();
    }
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
