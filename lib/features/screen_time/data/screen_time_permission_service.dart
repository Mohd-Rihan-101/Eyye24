import '../domain/screen_time_access.dart';
import 'screen_time_native_api.dart';

/// The platform permission behind Screen Time.
abstract interface class ScreenTimePermissionService {
  Future<ScreenTimeAccess> status();

  /// Starts the platform flow. Android opens Usage Access settings (the
  /// result arrives when the app resumes); iOS shows Apple's prompt.
  Future<ScreenTimeAccess> request({bool child = false});
}

ScreenTimeAccess _guard(Object error) => switch (error) {
  ScreenTimeNotConfiguredException() => ScreenTimeAccess.notConfigured,
  ScreenTimeAccessDeniedException() => ScreenTimeAccess.denied,
  _ => ScreenTimeAccess.unavailable,
};

class AndroidScreenTimePermissionService
    implements ScreenTimePermissionService {
  const AndroidScreenTimePermissionService(this._api);

  final AndroidUsageStatsApi _api;

  @override
  Future<ScreenTimeAccess> status() async {
    try {
      return await _api.usageAccessStatus();
    } catch (e) {
      return _guard(e);
    }
  }

  @override
  Future<ScreenTimeAccess> request({bool child = false}) async {
    try {
      if (!await _api.openUsageAccessSettings()) {
        return ScreenTimeAccess.unavailable;
      }
      return await _api.usageAccessStatus();
    } catch (e) {
      return _guard(e);
    }
  }
}

class IosScreenTimePermissionService implements ScreenTimePermissionService {
  const IosScreenTimePermissionService(this._api);

  final IosFamilyControlsApi _api;

  @override
  Future<ScreenTimeAccess> status() async {
    try {
      return await _api.authorizationStatus();
    } catch (e) {
      return _guard(e);
    }
  }

  @override
  Future<ScreenTimeAccess> request({bool child = false}) async {
    try {
      return await _api.requestAuthorization(child: child);
    } catch (e) {
      return _guard(e);
    }
  }
}
