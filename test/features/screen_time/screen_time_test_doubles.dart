import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:eyye24_app/core/demo/demo_mode.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/features/screen_time/data/screen_time_native_api.dart';
import 'package:eyye24_app/features/screen_time/data/screen_time_sync_repository.dart';
import 'package:eyye24_app/features/screen_time/domain/screen_time.dart';
import 'package:eyye24_app/features/screen_time/domain/screen_time_access.dart';
import 'package:eyye24_app/features/screen_time/presentation/providers/screen_time_providers.dart';

import '../../support/demo_test_doubles.dart';
import '../family/family_test_doubles.dart';

/// Fixed "now": Sunday 22 Nov 2026, 15:00 local.
final testNow = DateTime(2026, 11, 22, 15);

/// Local time on [day] days before [testNow]'s date.
DateTime at(int daysAgo, int hour, [int minute = 0]) =>
    DateTime(2026, 11, 22 - daysAgo, hour, minute);

/// Builds the flattened `[pkg, class, type, timeMs]` event list.
class EventsBuilder {
  final List<int> events = [];

  void resume(int pkg, DateTime t, {int cls = 0}) => events.addAll([
    pkg,
    cls,
    UsageEventType.resumed,
    t.millisecondsSinceEpoch,
  ]);

  void pause(int pkg, DateTime t, {int cls = 0}) => events.addAll([
    pkg,
    cls,
    UsageEventType.paused,
    t.millisecondsSinceEpoch,
  ]);

  void screenOff(DateTime t) => events.addAll([
    -1,
    -1,
    UsageEventType.screenOff,
    t.millisecondsSinceEpoch,
  ]);

  /// Foreground session [from]..[to] for [pkg].
  void session(int pkg, DateTime from, DateTime to) {
    resume(pkg, from);
    pause(pkg, to);
  }
}

class FakeAndroidUsageStatsApi implements AndroidUsageStatsApi {
  FakeAndroidUsageStatsApi({this.access = ScreenTimeAccess.denied});

  ScreenTimeAccess access;
  RawUsageEvents? events;
  Object? queryError;
  bool settingsOpenable = true;
  int settingsOpened = 0;
  final List<(DateTime, DateTime)> queries = [];

  @override
  Future<ScreenTimeAccess> usageAccessStatus() async => access;

  @override
  Future<bool> openUsageAccessSettings() async {
    settingsOpened++;
    return settingsOpenable;
  }

  @override
  Future<RawUsageEvents> queryUsageEvents(DateTime start, DateTime end) async {
    queries.add((start, end));
    if (access != ScreenTimeAccess.granted) {
      throw const ScreenTimeAccessDeniedException();
    }
    if (queryError != null) throw queryError!;
    return events ??
        const RawUsageEvents(
          ownPackage: 'com.eyye24.app',
          homePackages: {},
          packages: [],
          events: [],
        );
  }
}

class FakeIosFamilyControlsApi implements IosFamilyControlsApi {
  FakeIosFamilyControlsApi({this.status = ScreenTimeAccess.notDetermined});

  ScreenTimeAccess status;

  /// Status after [requestAuthorization].
  ScreenTimeAccess requestResult = ScreenTimeAccess.granted;
  bool notConfigured = false;
  final List<String> calls = [];
  IosActivitySelection selection = const IosActivitySelection();
  IosActivitySelection? pickResult;
  Duration? threshold;
  Duration? sharedLimit;

  void _check() {
    if (notConfigured) throw const ScreenTimeNotConfiguredException();
  }

  @override
  Future<ScreenTimeAccess> authorizationStatus() async {
    _check();
    return status;
  }

  @override
  Future<ScreenTimeAccess> requestAuthorization({required bool child}) async {
    _check();
    calls.add(child ? 'request:child' : 'request:individual');
    return status = requestResult;
  }

  @override
  Future<void> revokeAuthorization() async {
    calls.add('revoke');
    status = ScreenTimeAccess.notDetermined;
  }

  @override
  Future<IosActivitySelection?> pickActivities() async {
    calls.add('pick');
    if (pickResult != null) selection = pickResult!;
    return pickResult;
  }

  @override
  Future<IosLimitAlerts> limitAlertsStatus() async =>
      IosLimitAlerts(selection: selection, threshold: threshold);

  @override
  Future<void> startLimitAlerts(Duration value) async {
    calls.add('start:${value.inMinutes}');
    threshold = value;
  }

  @override
  Future<void> stopLimitAlerts() async {
    calls.add('stop');
    threshold = null;
  }

  @override
  Future<void> shareDailyLimit(Duration limit) async => sharedLimit = limit;
}

class FakeScreenTimeSync implements ScreenTimeSyncRepository {
  FakeScreenTimeSync({this.error});

  Object? error;
  final List<List<DailyScreenTime>> uploads = [];

  @override
  bool get isAvailable => true;

  @override
  Future<void> uploadDailySnapshots(List<DailyScreenTime> days) async {
    if (error != null) throw error!;
    uploads.add(days);
  }
}

/// Overrides for a signed-in user (id 1) on [platform].
List<Override> screenTimeOverrides({
  required ScreenTimePlatform platform,
  FakeLocalStore? store,
  FakeAndroidUsageStatsApi? android,
  FakeIosFamilyControlsApi? ios,
  ScreenTimeSyncRepository? sync,
  bool demoMode = true,
}) => [
  ...familyTestOverrides(FakeFamilyRemoteDataSource()),
  localStoreProvider.overrideWithValue(store ?? FakeLocalStore()),
  demoModeProvider.overrideWithValue(demoMode),
  screenTimePlatformProvider.overrideWithValue(platform),
  screenTimeClockProvider.overrideWithValue(() => testNow),
  androidUsageStatsApiProvider.overrideWithValue(
    android ?? FakeAndroidUsageStatsApi(),
  ),
  iosFamilyControlsApiProvider.overrideWithValue(
    ios ?? FakeIosFamilyControlsApi(),
  ),
  if (sync != null) screenTimeSyncRepositoryProvider.overrideWithValue(sync),
];

const consentKey = 'eyye24_local_screen_time_consent_1';
const snapshotKey = 'eyye24_local_screen_time_snapshot_1';
const settingsKey = 'eyye24_local_screen_time_settings_1';
