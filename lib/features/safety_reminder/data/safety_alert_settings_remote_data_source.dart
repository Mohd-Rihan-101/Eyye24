import 'package:dio/dio.dart';

import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../domain/safety_alert_setting.dart';

/// The signed-in user's loud safety alert switches
/// (`GET/PATCH /safety-reminder/alert-settings`, SAFETY-REMINDER-APIs.txt).
///
/// The server returns only the switches that have an effect for this user,
/// so an absent one must not be shown. An older backend answers `404`.
abstract class SafetyAlertSettingsRemoteDataSource {
  Future<Map<SafetyAlertSetting, bool>> fetch();

  /// Sends one change; returns what the server now holds.
  Future<Map<SafetyAlertSetting, bool>> update(
    SafetyAlertSetting setting,
    bool enabled,
  );
}

class SafetyAlertSettingsRemoteDataSourceImpl
    implements SafetyAlertSettingsRemoteDataSource {
  SafetyAlertSettingsRemoteDataSourceImpl(this._client);

  /// The shared authenticated client (its `AuthInterceptor` adds the token).
  final ApiClient _client;

  static final _json = Options(
    headers: {'Accept': 'application/json'},
    contentType: Headers.jsonContentType,
  );

  @override
  Future<Map<SafetyAlertSetting, bool>> fetch() async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.safetyAlertSettings,
      options: _json,
    );
    return _settings(response.data);
  }

  @override
  Future<Map<SafetyAlertSetting, bool>> update(
    SafetyAlertSetting setting,
    bool enabled,
  ) async {
    final response = await _client.patch<dynamic>(
      ApiEndpoints.safetyAlertSettings,
      data: {
        'settings': {setting.wireValue: enabled},
      },
      options: _json,
    );
    final settings = _settings(response.data);
    // Anything but the value sent is not a confirmation of this change.
    if (settings[setting] != enabled) throw _unexpected();
    return settings;
  }

  /// Keys this app does not know are ignored (a newer backend).
  static Map<SafetyAlertSetting, bool> _settings(Object? body) {
    if (body is! Map || body['success'] != true) throw _unexpected();
    final data = body['data'];
    final settings = data is Map ? data['settings'] : null;
    if (settings is! Map) throw _unexpected();
    final result = <SafetyAlertSetting, bool>{};
    for (final setting in SafetyAlertSetting.values) {
      if (!settings.containsKey(setting.wireValue)) continue;
      final value = settings[setting.wireValue];
      if (value is! bool) throw _unexpected();
      result[setting] = value;
    }
    return Map.unmodifiable(result);
  }

  static ServerException _unexpected() =>
      const ServerException('The server returned an unexpected response.');
}
