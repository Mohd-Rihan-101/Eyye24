import 'package:dio/dio.dart';

import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import 'installation_id_store.dart';

/// Registers this installation's FCM token against the signed-in user on
/// the Laravel backend.
///
/// Contract (EYYE24_FCM_All_18_APIs_Postman_Collection.json, plus the
/// response fields confirmed by the team):
///   * `POST /devices/register` with JSON
///     `{device_id, device_name, platform, fcm_token, app_version}` —
///     `device_id` is this INSTALLATION's id ([InstallationIdStore]). The
///     response's `data.id` is the backend's database id for the record;
///     `data.device_id` echoes the installation id.
///   * `DELETE /devices/{id}` takes the database id (`data.id`, i.e.
///     `user_devices.id`), NOT the installation id.
///   * `GET /devices` is not used by the app.
///
/// Both calls throw the usual `AppException`s on failure; the controller
/// surfaces them, it never swallows them.
abstract class DeviceTokenRemoteDataSource {
  /// Associates [token] with the user the bearer token belongs to and
  /// returns the backend's database id for this record (`data.id`), used
  /// only in the `DELETE /devices/{id}` path.
  Future<String> register({required String token, required String platform});

  /// Deletes the record [deviceId] — always a database id this installation
  /// got back from [register] for the same signed-in user, never one picked
  /// from `GET /devices`. Called while the bearer token is still valid.
  Future<void> unregister({required String deviceId});
}

class DeviceTokenRemoteDataSourceImpl implements DeviceTokenRemoteDataSource {
  DeviceTokenRemoteDataSourceImpl(
    this._client, {
    required InstallationIdStore installationIds,
    required String appVersion,
    // ignore: prefer_initializing_formals
  }) : _installationIds = installationIds,
       // ignore: prefer_initializing_formals
       _appVersion = appVersion;

  /// The shared authenticated client — its `AuthInterceptor` attaches the
  /// bearer token, so nothing here touches it. Request bodies are never
  /// logged (see `LoggingInterceptor`), so the FCM token isn't either.
  final ApiClient _client;
  final InstallationIdStore _installationIds;
  final String _appVersion;

  static final _json = Options(headers: {'Accept': 'application/json'});

  /// A generic label: the app has no device-model plugin, and the backend
  /// only shows it in device lists.
  static String deviceNameFor(String platform) => switch (platform) {
    'android' => 'Android device',
    'ios' => 'iOS device',
    _ => 'Mobile device',
  };

  @override
  Future<String> register({
    required String token,
    required String platform,
  }) async {
    final installationId = await _installationIds.read(platform: platform);
    final response = await _client.post<dynamic>(
      ApiEndpoints.devicesRegister,
      data: {
        'device_id': installationId,
        'device_name': deviceNameFor(platform),
        'platform': platform,
        'fcm_token': token,
        'app_version': _appVersion,
      },
      options: _json,
    );

    final data = _envelope(response.data)['data'];
    if (data is! Map) throw _unexpected();
    final id = data['id'];
    if (!((id is int && id > 0) || (id is String && id.trim().isNotEmpty))) {
      throw _unexpected();
    }
    // `data.device_id` is the installation id, never the record id. If the
    // backend echoes a different one, this response isn't ours to trust.
    final echoed = data['device_id'];
    if (echoed != null && '$echoed' != installationId) throw _unexpected();
    return '$id';
  }

  @override
  Future<void> unregister({required String deviceId}) async {
    final response = await _client.delete<dynamic>(
      ApiEndpoints.device(deviceId),
      options: _json,
    );
    final body = response.data;
    // 200 with an envelope, or 204 with no body.
    if (body is Map) _envelope(body);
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
