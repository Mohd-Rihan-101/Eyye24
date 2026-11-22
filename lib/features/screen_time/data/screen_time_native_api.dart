import 'package:flutter/services.dart';

import '../domain/screen_time_access.dart';

/// The native Screen Time channel (`com.eyye24.app/screen_time`):
/// Android `ScreenTimeChannel.kt`; iOS `ScreenTimeChannel.swift` once the
/// iOS Screen Time targets are added in Xcode (docs/SCREEN_TIME.md).
const screenTimeChannel = MethodChannel('com.eyye24.app/screen_time');

/// This build has no native Screen Time handler.
class ScreenTimeNotConfiguredException implements Exception {
  const ScreenTimeNotConfiguredException();
}

/// The platform permission is missing or was revoked.
class ScreenTimeAccessDeniedException implements Exception {
  const ScreenTimeAccessDeniedException();
}

/// The OS could not provide usage data right now.
class ScreenTimeUnavailableException implements Exception {
  const ScreenTimeUnavailableException([this.message]);
  final String? message;
}

Future<T?> _invoke<T>(String method, [Object? args]) async {
  try {
    return await screenTimeChannel.invokeMethod<T>(method, args);
  } on MissingPluginException {
    throw const ScreenTimeNotConfiguredException();
  } on PlatformException catch (e) {
    if (e.code == 'PERMISSION_DENIED') {
      throw const ScreenTimeAccessDeniedException();
    }
    if (e.code == 'NOT_CONFIGURED') {
      throw const ScreenTimeNotConfiguredException();
    }
    throw ScreenTimeUnavailableException(e.message);
  }
}

/// Raw foreground events from Android, as `[pkg, class, type, timeMs]`
/// quadruples (see [UsageEventType]).
class RawUsageEvents {
  const RawUsageEvents({
    required this.ownPackage,
    required this.homePackages,
    required this.packages,
    required this.events,
    this.labels = const {},
    this.categories = const {},
    this.firstEventMs,
  });

  final String ownPackage;
  final Set<String> homePackages;
  final List<String> packages;
  final List<int> events;

  /// Time of the oldest retained event of any type in the queried range, or
  /// null when Android returned none. Marks where usage history begins.
  final int? firstEventMs;

  /// Where retained history begins: [firstEventMs], else the oldest
  /// foreground event (a later, more conservative start), else null.
  int? get historyStartMs =>
      firstEventMs ?? (events.length >= 4 ? events[3] : null);

  /// Display names by package; missing when Android hides the package.
  final Map<String, String> labels;
  final Map<String, String> categories;

  static RawUsageEvents fromMap(Map<Object?, Object?> map) {
    final labels = <String, String>{};
    final categories = <String, String>{};
    final apps = (map['apps'] as Map?) ?? const {};
    for (final MapEntry(:key, :value) in apps.entries) {
      if (key is! String || value is! Map) continue;
      if (value['label'] case final String label) labels[key] = label;
      if (value['category'] case final String category) {
        categories[key] = category;
      }
    }
    final events = [
      ...((map['events'] as List?) ?? const []).map((e) => (e as num).toInt()),
    ];
    return RawUsageEvents(
      ownPackage: map['ownPackage'] as String? ?? '',
      homePackages: {
        ...((map['homePackages'] as List?) ?? const []).whereType<String>(),
      },
      packages: [
        ...((map['packages'] as List?) ?? const []).whereType<String>(),
      ],
      events: events,
      labels: labels,
      categories: categories,
      firstEventMs: (map['firstEventMs'] as num?)?.toInt(),
    );
  }
}

abstract final class UsageEventType {
  static const resumed = 1;
  static const paused = 2;
  static const screenOff = 3;
}

/// Android: UsageStatsManager behind Usage Access.
abstract interface class AndroidUsageStatsApi {
  Future<ScreenTimeAccess> usageAccessStatus();

  /// Opens the system Usage Access screen; false if it could not be opened.
  Future<bool> openUsageAccessSettings();

  Future<RawUsageEvents> queryUsageEvents(DateTime start, DateTime end);
}

/// iOS: FamilyControls + DeviceActivity (iOS 16+).
abstract interface class IosFamilyControlsApi {
  Future<ScreenTimeAccess> authorizationStatus();

  /// [child]: Apple Family Sharing child authorization (a parent/guardian
  /// approves on the child's iPhone); otherwise individual authorization.
  Future<ScreenTimeAccess> requestAuthorization({required bool child});

  Future<void> revokeAuthorization();

  /// Presents Apple's FamilyActivityPicker; null when cancelled.
  Future<IosActivitySelection?> pickActivities();

  Future<IosLimitAlerts> limitAlertsStatus();

  /// Starts a daily DeviceActivity schedule whose threshold event triggers
  /// a local notification from the monitor extension. Blocks nothing.
  Future<void> startLimitAlerts(Duration threshold);

  Future<void> stopLimitAlerts();

  /// Shares the daily limit (minutes only) with the report extension via
  /// the App Group, so Apple's report can show remaining time.
  Future<void> shareDailyLimit(Duration limit);
}

class MethodChannelAndroidUsageStatsApi implements AndroidUsageStatsApi {
  const MethodChannelAndroidUsageStatsApi();

  @override
  Future<ScreenTimeAccess> usageAccessStatus() async =>
      ScreenTimeAccess.fromNative(await _invoke<String>('usageAccessStatus'));

  @override
  Future<bool> openUsageAccessSettings() async =>
      await _invoke<bool>('openUsageAccessSettings') ?? false;

  @override
  Future<RawUsageEvents> queryUsageEvents(DateTime start, DateTime end) async {
    final map = await _invoke<Map<Object?, Object?>>('queryUsageEvents', {
      'startMs': start.millisecondsSinceEpoch,
      'endMs': end.millisecondsSinceEpoch,
    });
    if (map == null) throw const ScreenTimeUnavailableException();
    return RawUsageEvents.fromMap(map);
  }
}

class MethodChannelIosFamilyControlsApi implements IosFamilyControlsApi {
  const MethodChannelIosFamilyControlsApi();

  @override
  Future<ScreenTimeAccess> authorizationStatus() async =>
      ScreenTimeAccess.fromNative(await _invoke<String>('authorizationStatus'));

  @override
  Future<ScreenTimeAccess> requestAuthorization({required bool child}) async =>
      ScreenTimeAccess.fromNative(
        await _invoke<String>('requestAuthorization', {
          'member': child ? 'child' : 'individual',
        }),
      );

  @override
  Future<void> revokeAuthorization() => _invoke<void>('revokeAuthorization');

  @override
  Future<IosActivitySelection?> pickActivities() async {
    final map = await _invoke<Map<Object?, Object?>>('pickActivities');
    return map == null ? null : IosActivitySelection.fromMap(map);
  }

  @override
  Future<IosLimitAlerts> limitAlertsStatus() async {
    final map = await _invoke<Map<Object?, Object?>>('limitAlertsStatus');
    final minutes = (map?['thresholdMinutes'] as num?)?.toInt();
    return IosLimitAlerts(
      selection: IosActivitySelection.fromMap(
        map?['selection'] as Map<Object?, Object?>?,
      ),
      threshold: minutes == null ? null : Duration(minutes: minutes),
    );
  }

  @override
  Future<void> startLimitAlerts(Duration threshold) => _invoke<void>(
    'startLimitAlerts',
    {'thresholdMinutes': threshold.inMinutes},
  );

  @override
  Future<void> stopLimitAlerts() => _invoke<void>('stopLimitAlerts');

  @override
  Future<void> shareDailyLimit(Duration limit) =>
      _invoke<void>('shareDailyLimit', {'minutes': limit.inMinutes});
}
