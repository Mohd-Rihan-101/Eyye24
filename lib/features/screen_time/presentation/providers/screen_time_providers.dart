import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/demo/demo_mode.dart';
import '../../../../core/storage/local_store.dart';
import '../../../../core/storage/user_scoped_notifier.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../data/screen_time_data_source.dart';
import '../../data/screen_time_local_stores.dart';
import '../../data/screen_time_native_api.dart';
import '../../data/screen_time_permission_service.dart';
import '../../data/screen_time_sync_repository.dart';
import '../../domain/screen_time.dart';
import '../../domain/screen_time_access.dart';

final screenTimePlatformProvider = Provider<ScreenTimePlatform>((ref) {
  if (kIsWeb) return ScreenTimePlatform.unsupported;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => ScreenTimePlatform.android,
    TargetPlatform.iOS => ScreenTimePlatform.ios,
    _ => ScreenTimePlatform.unsupported,
  };
});

final screenTimeClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

final androidUsageStatsApiProvider = Provider<AndroidUsageStatsApi>(
  (ref) => const MethodChannelAndroidUsageStatsApi(),
);

final iosFamilyControlsApiProvider = Provider<IosFamilyControlsApi>(
  (ref) => const MethodChannelIosFamilyControlsApi(),
);

/// Sample data is used only on platforms with no native source, and only in
/// demo builds. Android and iOS never show sample usage.
final screenTimeUsesSampleDataProvider = Provider<bool>(
  (ref) =>
      ref.watch(screenTimePlatformProvider) == ScreenTimePlatform.unsupported &&
      ref.watch(demoModeProvider),
);

/// Usage source for the Flutter dashboard. iOS has none: its usage is only
/// shown inside Apple's DeviceActivityReport view.
final screenTimeDataSourceProvider = Provider<ScreenTimeDataSource?>((ref) {
  return switch (ref.watch(screenTimePlatformProvider)) {
    ScreenTimePlatform.android => AndroidScreenTimeDataSource(
      ref.watch(androidUsageStatsApiProvider),
    ),
    ScreenTimePlatform.ios => null,
    ScreenTimePlatform.unsupported =>
      ref.watch(screenTimeUsesSampleDataProvider)
          ? const DemoScreenTimeDataSource()
          : null,
  };
});

final screenTimePermissionServiceProvider =
    Provider<ScreenTimePermissionService?>((ref) {
      return switch (ref.watch(screenTimePlatformProvider)) {
        ScreenTimePlatform.android => AndroidScreenTimePermissionService(
          ref.watch(androidUsageStatsApiProvider),
        ),
        ScreenTimePlatform.ios => IosScreenTimePermissionService(
          ref.watch(iosFamilyControlsApiProvider),
        ),
        ScreenTimePlatform.unsupported => null,
      };
    });

final _userIdProvider = Provider<int?>(
  (ref) => ref.watch(authSessionProvider.select((s) => s.user?.id)),
);

final screenTimeConsentRepositoryProvider =
    Provider<ScreenTimeConsentRepository>(
      (ref) => ScreenTimeConsentRepository(
        ref.watch(localStoreProvider),
        ref.watch(_userIdProvider),
      ),
    );

final screenTimeSnapshotStoreProvider = Provider<ScreenTimeSnapshotStore>(
  (ref) => ScreenTimeSnapshotStore(
    ref.watch(localStoreProvider),
    ref.watch(_userIdProvider),
  ),
);

final screenTimeSyncRepositoryProvider = Provider<ScreenTimeSyncRepository>(
  (ref) => const NotConnectedScreenTimeSync(),
);

/// The signed-in user's Screen Time settings, saved on this device.
///
/// The daily limit is informational (Android: compared with measured usage;
/// iPhone: optional threshold alert). Nothing is blocked.
class ScreenTimeSettingsController
    extends UserScopedNotifier<ScreenTimeSettings> {
  @override
  String get storageName => 'screen_time_settings';

  @override
  ScreenTimeSettings get initial => const ScreenTimeSettings();

  @override
  ScreenTimeSettings fromJson(Map<String, dynamic> json) {
    final minutes = json['daily_limit_minutes'];
    final limit = minutes is int ? Duration(minutes: minutes) : null;
    // Only accept a limit the picker offers; anything else -> default.
    return ScreenTimeSettings.limitOptions.contains(limit)
        ? ScreenTimeSettings(dailyLimit: limit!)
        : initial;
  }

  @override
  Map<String, dynamic> toJson(ScreenTimeSettings value) => {
    'daily_limit_minutes': value.dailyLimit.inMinutes,
  };

  void setDailyLimit(Duration limit) =>
      commit(ScreenTimeSettings(dailyLimit: limit));
}

final screenTimeSettingsProvider =
    NotifierProvider<ScreenTimeSettingsController, ScreenTimeSettings>(
      ScreenTimeSettingsController.new,
    );

// ---------------------------------------------------------------------------
// Dashboard state
// ---------------------------------------------------------------------------

enum ScreenTimePhase {
  checking,

  /// The user has not agreed (or withdrew).
  consentRequired,

  /// Usage Access off (Android) / not authorized (iOS).
  accessRequired,

  /// Android/demo usage loaded.
  ready,

  /// Access granted but nothing recorded in the last 7 days yet.
  noData,

  /// iOS authorized: Apple's on-device report view is shown.
  iosReport,

  /// The platform can't provide Screen Time here (see [ScreenTimeState.message]).
  unavailable,

  /// The native Screen Time code is not part of this build.
  notConfigured,
}

class ScreenTimeState {
  const ScreenTimeState({
    required this.phase,
    required this.platform,
    this.access,
    this.consent = ScreenTimeConsent.none,
    this.report,
    this.isStale = false,
    this.sync,
    this.iosAlerts,
    this.message,
  });

  final ScreenTimePhase phase;
  final ScreenTimePlatform platform;
  final ScreenTimeAccess? access;
  final ScreenTimeConsent consent;
  final ScreenTimeReport? report;

  /// [report] is a saved snapshot shown because the latest read failed.
  final bool isStale;
  final ScreenTimeSyncStatus? sync;
  final IosLimitAlerts? iosAlerts;
  final String? message;

  ScreenTimeState withAlerts(IosLimitAlerts alerts) => ScreenTimeState(
    phase: phase,
    platform: platform,
    access: access,
    consent: consent,
    report: report,
    isStale: isStale,
    sync: sync,
    iosAlerts: alerts,
    message: message,
  );
}

/// Consent → platform permission → data → local snapshot → sync status.
class ScreenTimeController extends Notifier<ScreenTimeState> {
  int _generation = 0;

  @override
  ScreenTimeState build() {
    final platform = ref.watch(screenTimePlatformProvider);
    ref.watch(screenTimeDataSourceProvider);
    ref.watch(screenTimePermissionServiceProvider);
    ref.watch(screenTimeConsentRepositoryProvider);
    ref.watch(screenTimeSnapshotStoreProvider);
    ref.watch(screenTimeSyncRepositoryProvider);
    Future.microtask(refresh);
    return ScreenTimeState(phase: ScreenTimePhase.checking, platform: platform);
  }

  DateTime _now() => ref.read(screenTimeClockProvider)();

  /// Re-evaluates everything; called on open, on resume and after actions.
  Future<void> refresh() async {
    if (!ref.mounted) return;
    final generation = ++_generation;
    bool live() => ref.mounted && generation == _generation;
    final platform = state.platform;

    if (platform == ScreenTimePlatform.unsupported) {
      final source = ref.read(screenTimeDataSourceProvider);
      if (source == null) {
        state = ScreenTimeState(
          phase: ScreenTimePhase.unavailable,
          platform: platform,
          message: 'Screen Time is available on Android phones and iPhones.',
        );
        return;
      }
      final report = await source.loadReport(_now());
      if (!live()) return;
      state = ScreenTimeState(
        phase: ScreenTimePhase.ready,
        platform: platform,
        report: report,
        sync: idleSyncStatus(platform),
      );
      return;
    }

    final permission = ref.read(screenTimePermissionServiceProvider)!;
    final consent = await ref.read(screenTimeConsentRepositoryProvider).load();
    if (!live()) return;
    if (!consent.granted) {
      // After a withdrawal, report whether the OS permission is still on so
      // the user can be pointed at the system switch.
      final access = consent.withdrawnAt == null
          ? null
          : await permission.status();
      if (!live()) return;
      state = ScreenTimeState(
        phase: ScreenTimePhase.consentRequired,
        platform: platform,
        consent: consent,
        access: access,
      );
      return;
    }

    final access = await permission.status();
    if (!live()) return;
    switch (access) {
      case ScreenTimeAccess.granted:
        break;
      case ScreenTimeAccess.notConfigured:
        state = ScreenTimeState(
          phase: ScreenTimePhase.notConfigured,
          platform: platform,
          consent: consent,
          access: access,
        );
        return;
      case ScreenTimeAccess.unavailable:
        state = ScreenTimeState(
          phase: ScreenTimePhase.unavailable,
          platform: platform,
          consent: consent,
          access: access,
          message: platform == ScreenTimePlatform.ios
              ? 'Screen Time reports need iOS 16 or later.'
              : 'This phone does not provide app usage data.',
        );
        return;
      case ScreenTimeAccess.denied || ScreenTimeAccess.notDetermined:
        state = ScreenTimeState(
          phase: ScreenTimePhase.accessRequired,
          platform: platform,
          consent: consent,
          access: access,
        );
        return;
    }

    if (platform == ScreenTimePlatform.ios) {
      IosLimitAlerts alerts;
      try {
        await shareIosDailyLimit(
          ref.read(screenTimeSettingsProvider).dailyLimit,
        );
        alerts = await ref
            .read(iosFamilyControlsApiProvider)
            .limitAlertsStatus();
      } catch (_) {
        alerts = const IosLimitAlerts();
      }
      if (!live()) return;
      state = ScreenTimeState(
        phase: ScreenTimePhase.iosReport,
        platform: platform,
        consent: consent,
        access: access,
        iosAlerts: alerts,
        sync: idleSyncStatus(platform),
      );
      return;
    }

    await _loadAndroid(consent, live);
  }

  Future<void> _loadAndroid(
    ScreenTimeConsent consent,
    bool Function() live,
  ) async {
    final platform = state.platform;
    final store = ref.read(screenTimeSnapshotStoreProvider);
    final ScreenTimeReport fresh;
    try {
      fresh = await ref.read(screenTimeDataSourceProvider)!.loadReport(_now());
    } on ScreenTimeAccessDeniedException {
      if (!live()) return;
      state = ScreenTimeState(
        phase: ScreenTimePhase.accessRequired,
        platform: platform,
        consent: consent,
        access: ScreenTimeAccess.denied,
      );
      return;
    } catch (_) {
      final snapshot = await store.load();
      if (!live()) return;
      state = snapshot == null
          ? ScreenTimeState(
              phase: ScreenTimePhase.unavailable,
              platform: platform,
              consent: consent,
              access: ScreenTimeAccess.granted,
              message: 'Usage data could not be read from this phone.',
            )
          : ScreenTimeState(
              phase: ScreenTimePhase.ready,
              platform: platform,
              consent: consent,
              access: ScreenTimeAccess.granted,
              // Re-dated: a snapshot from an earlier day never shows that
              // day as "today".
              report: snapshot.asOf(_now()),
              isStale: true,
              sync: idleSyncStatus(platform),
            );
      return;
    }
    // Superseded (e.g. consent withdrawn mid-read): save and sync nothing.
    if (!live()) return;
    // Days Android no longer has events for come from earlier saved reads.
    final report = fresh.mergedWith(await store.load());
    if (!live()) return;
    await store.save(report);
    if (!live()) return;
    final sync = await _sync(report);
    if (!live()) return;
    state = ScreenTimeState(
      phase: report.hasAnyUsage
          ? ScreenTimePhase.ready
          : ScreenTimePhase.noData,
      platform: platform,
      consent: consent,
      access: ScreenTimeAccess.granted,
      report: report,
      sync: sync,
    );
  }

  Future<ScreenTimeSyncStatus> _sync(ScreenTimeReport report) async {
    final sync = ref.read(screenTimeSyncRepositoryProvider);
    if (!sync.isAvailable) return idleSyncStatus(state.platform);
    try {
      await sync.uploadDailySnapshots(report.week.days);
      return ScreenTimeSyncStatus(
        ScreenTimeSyncState.synced,
        lastSyncedAt: _now(),
      );
    } catch (_) {
      return const ScreenTimeSyncStatus(ScreenTimeSyncState.failed);
    }
  }

  Future<void> grantConsent() async {
    await ref.read(screenTimeConsentRepositoryProvider).grant(_now());
    await refresh();
  }

  /// Stops reading, deletes the local snapshot, and on iPhone stops alerts
  /// and revokes the Family Controls authorization. Android's Usage Access
  /// can only be turned off by the user in system settings.
  Future<void> withdrawConsent() async {
    // Invalidate any read in flight first, so it can't save or upload after
    // the snapshot is deleted below.
    _generation++;
    await ref.read(screenTimeConsentRepositoryProvider).withdraw(_now());
    await ref.read(screenTimeSnapshotStoreProvider).clear();
    if (state.platform == ScreenTimePlatform.ios) {
      final api = ref.read(iosFamilyControlsApiProvider);
      try {
        await api.stopLimitAlerts();
        await api.revokeAuthorization();
      } catch (_) {}
    }
    await refresh();
  }

  /// Android: opens Usage Access settings (re-checked on resume).
  /// iOS: Apple's authorization prompt.
  Future<void> requestAccess({bool child = false}) async {
    final permission = ref.read(screenTimePermissionServiceProvider);
    if (permission == null) return;
    final result = await permission.request(child: child);
    if (!ref.mounted) return;
    if (state.platform == ScreenTimePlatform.android &&
        result == ScreenTimeAccess.unavailable) {
      state = ScreenTimeState(
        phase: ScreenTimePhase.accessRequired,
        platform: state.platform,
        consent: state.consent,
        access: state.access,
        message:
            'Usage Access settings could not be opened. Open Settings › Apps '
            '› Special app access › Usage access, then turn on EYYE24.',
      );
      return;
    }
    if (state.platform == ScreenTimePlatform.ios) await refresh();
  }

  /// Android: the system switch to turn Usage Access off after withdrawing.
  Future<void> openSystemSettings() async {
    try {
      await ref.read(androidUsageStatsApiProvider).openUsageAccessSettings();
    } catch (_) {}
  }

  // -- iOS daily-limit alerts -------------------------------------------------

  /// Best effort: without the App Group the report just omits the limit.
  Future<void> shareIosDailyLimit(Duration limit) async {
    if (state.platform != ScreenTimePlatform.ios) return;
    try {
      await ref.read(iosFamilyControlsApiProvider).shareDailyLimit(limit);
    } catch (_) {}
  }

  Future<void> pickIosActivities() async {
    final api = ref.read(iosFamilyControlsApiProvider);
    try {
      await api.pickActivities();
      await _reloadAlerts();
    } catch (_) {}
  }

  Future<bool> startIosLimitAlerts(Duration threshold) async {
    try {
      await ref.read(iosFamilyControlsApiProvider).startLimitAlerts(threshold);
      await _reloadAlerts();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopIosLimitAlerts() async {
    try {
      await ref.read(iosFamilyControlsApiProvider).stopLimitAlerts();
      await _reloadAlerts();
    } catch (_) {}
  }

  Future<void> _reloadAlerts() async {
    final alerts = await ref
        .read(iosFamilyControlsApiProvider)
        .limitAlertsStatus();
    if (ref.mounted) state = state.withAlerts(alerts);
  }
}

final screenTimeControllerProvider =
    NotifierProvider.autoDispose<ScreenTimeController, ScreenTimeState>(
      ScreenTimeController.new,
    );
