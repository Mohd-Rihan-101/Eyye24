/// Platform, permission, consent and sync state for Screen Time.
library;

/// Which native Screen Time implementation applies.
enum ScreenTimePlatform {
  /// UsageStatsManager behind the "Usage Access" permission.
  android,

  /// Apple FamilyControls / DeviceActivity. Usage is shown only inside
  /// Apple's DeviceActivityReport view — never read by EYYE24.
  ios,

  /// Anything else (desktop, web, tests). Demo builds show sample data.
  unsupported,
}

/// The platform permission EYYE24 needs to show Screen Time.
enum ScreenTimeAccess {
  /// Android Usage Access on / iOS Family Controls authorization approved.
  granted,

  /// Android Usage Access off / iOS authorization denied.
  denied,

  /// iOS: never asked yet.
  notDetermined,

  /// The OS can't provide it (e.g. iOS < 16, no usage stats service).
  unavailable,

  /// This build has no native Screen Time code (e.g. the iOS Family Controls
  /// capability / extensions are not set up yet).
  notConfigured;

  /// Parses the native channel's status string.
  static ScreenTimeAccess fromNative(String? value) => switch (value) {
    'granted' || 'approved' => granted,
    'denied' => denied,
    'notDetermined' => notDetermined,
    'unavailable' || 'unsupported' => unavailable,
    _ => unavailable,
  };
}

/// The user's informed consent to EYYE24 reading Screen Time on this device.
class ScreenTimeConsent {
  const ScreenTimeConsent({this.grantedAt, this.withdrawnAt});

  static const none = ScreenTimeConsent();

  final DateTime? grantedAt;
  final DateTime? withdrawnAt;

  bool get granted => grantedAt != null;

  Map<String, dynamic> toJson() => {
    if (grantedAt != null) 'granted_at': grantedAt!.toUtc().toIso8601String(),
    if (withdrawnAt != null)
      'withdrawn_at': withdrawnAt!.toUtc().toIso8601String(),
  };

  static ScreenTimeConsent fromJson(Map<String, dynamic> json) {
    DateTime? parse(Object? v) =>
        v is String ? DateTime.tryParse(v)?.toLocal() : null;
    return ScreenTimeConsent(
      grantedAt: parse(json['granted_at']),
      withdrawnAt: parse(json['withdrawn_at']),
    );
  }
}

enum ScreenTimeSyncState {
  /// No agreed backend Screen Time API exists yet; data stays on the device.
  notConnected,

  /// The platform does not allow usage data to leave the device (iOS).
  unsupportedOnPlatform,

  synced,
  failed,
}

class ScreenTimeSyncStatus {
  const ScreenTimeSyncStatus(this.state, {this.lastSyncedAt});

  final ScreenTimeSyncState state;
  final DateTime? lastSyncedAt;
}

/// Counts of what the user picked in Apple's FamilyActivityPicker. The
/// opaque tokens themselves stay in native code and are never sent to Dart.
class IosActivitySelection {
  const IosActivitySelection({
    this.applications = 0,
    this.categories = 0,
    this.webDomains = 0,
  });

  final int applications;
  final int categories;
  final int webDomains;

  bool get isEmpty => applications + categories + webDomains == 0;

  static IosActivitySelection fromMap(Map<Object?, Object?>? map) =>
      IosActivitySelection(
        applications: (map?['applications'] as num?)?.toInt() ?? 0,
        categories: (map?['categories'] as num?)?.toInt() ?? 0,
        webDomains: (map?['webDomains'] as num?)?.toInt() ?? 0,
      );
}

/// iOS daily-limit alert (DeviceActivity threshold) status.
class IosLimitAlerts {
  const IosLimitAlerts({
    this.selection = const IosActivitySelection(),
    this.threshold,
  });

  final IosActivitySelection selection;

  /// Set while a DeviceActivity schedule with a threshold event is running.
  final Duration? threshold;

  bool get isMonitoring => threshold != null;
}
