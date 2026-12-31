import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/retry_policy.dart';
import 'package:eyye24_app/features/location/data/connectivity_signal.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_providers.dart';
import 'package:eyye24_app/features/safety_reminder/data/safety_alert_settings_remote_data_source.dart';
import 'package:eyye24_app/features/safety_reminder/data/safety_reminder_remote_data_source.dart';
import 'package:eyye24_app/features/safety_reminder/domain/safety_alert_setting.dart';
import 'package:eyye24_app/features/safety_reminder/domain/safety_reminder.dart';
import 'package:eyye24_app/features/safety_reminder/presentation/providers/safety_reminder_controller.dart';

const testUuid = '3f0e8c1a-6b2d-4c7e-9a51-0d2f6b7c8e90';

/// The documented common `data` object (SAFETY-REMINDER-APIs.txt).
/// `configured` is left out unless given, like an older backend.
Map<String, Object?> reminderJson({
  bool? configured,
  bool enabled = true,
  int intervalHours = 12,
  Object? nextDueAt = '2026-12-21T22:00:00.000000Z',
  Object? lastCheckInAt = '2026-12-21T10:00:00.000000Z',
  String status = 'ok',
  Object? missedAlertSentAt,
  String serverTime = '2026-12-21T10:00:05.000000Z',
}) => {
  'enabled': enabled,
  'configured': ?configured,
  'interval_hours': intervalHours,
  'next_due_at': nextDueAt,
  'last_check_in_at': lastCheckInAt,
  'status': status,
  'missed_alert_sent_at': missedAlertSentAt,
  'grace_minutes': 60,
  'server_time': serverTime,
};

Map<String, Object?> envelope(Map<String, Object?> data, {String? message}) => {
  'success': true,
  'message': ?message,
  'data': data,
};

Map<String, Object?> checkInEnvelope({
  bool replayed = false,
  String uuid = testUuid,
  Map<String, Object?>? reminder,
}) => {
  'success': true,
  'message': replayed ? 'Check-in already recorded.' : 'Check-in recorded.',
  'data': {
    ...(reminder ?? reminderJson()),
    'check_in': {
      'check_in_id': 901,
      'check_in_uuid': uuid,
      'checked_in_at': '2026-12-21T10:00:00.000000Z',
    },
    'replayed': replayed,
  },
};

/// A server reminder as the domain sees it. [configured] null is an older
/// backend that does not send the flag.
SafetyReminder serverReminder({
  bool enabled = true,
  bool? configured,
  ReminderInterval interval = ReminderInterval.twelveHours,
  DateTime? next,
  DateTime? last,
  SafetyReminderStatus? status,
  DateTime? missedAlertSentAt,
}) => SafetyReminder(
  enabled: enabled,
  configured: configured,
  interval: interval,
  status:
      status ?? (enabled ? SafetyReminderStatus.ok : SafetyReminderStatus.off),
  nextCheckInAt: enabled
      ? (next ?? DateTime.now().add(interval.duration))
      : null,
  lastCheckInAt: last,
  missedAlertSentAt: missedAlertSentAt,
);

/// Stand-in for `GET/PATCH /safety-reminder/alert-settings`: holds [values]
/// like the server would. Empty (the default) = the features are off.
class FakeSafetyAlertSettingsRemote
    implements SafetyAlertSettingsRemoteDataSource {
  FakeSafetyAlertSettingsRemote([this.values = const {}]);

  Map<SafetyAlertSetting, bool> values;
  Object? fetchError;
  Object? updateError;
  int fetchCount = 0;
  final List<(SafetyAlertSetting, bool)> updates = [];

  /// When set, each update waits for it before answering.
  Completer<void>? updateGate;

  @override
  Future<Map<SafetyAlertSetting, bool>> fetch() async {
    fetchCount++;
    if (fetchError != null) throw fetchError!;
    return values;
  }

  @override
  Future<Map<SafetyAlertSetting, bool>> update(
    SafetyAlertSetting setting,
    bool enabled,
  ) async {
    updates.add((setting, enabled));
    await updateGate?.future;
    if (updateError != null) throw updateError!;
    return values = {...values, setting: enabled};
  }
}

/// Answers from [reminder] and records calls. Each call can be made to fail
/// with [failFetch] / [failUpdate] / [failCheckIn] (a queue: one error per
/// call, then success).
class FakeSafetyReminderRemote implements SafetyReminderRemoteDataSource {
  FakeSafetyReminderRemote({SafetyReminder? reminder})
    : reminder = reminder ?? serverReminder(enabled: false);

  SafetyReminder reminder;
  final List<Object> failFetch = [];
  final List<Object> failUpdate = [];
  final List<Object> failCheckIn = [];
  int fetchCalls = 0;
  final List<({bool enabled, ReminderInterval interval})> updates = [];
  final List<String> checkInUuids = [];
  final Set<String> _recorded = {};

  /// When set, `checkIn` waits for it, so a test can look at the
  /// optimistic state.
  Completer<void>? checkInGate;
  Completer<void>? updateGate;

  @override
  Future<SafetyReminder> fetch() async {
    fetchCalls++;
    if (failFetch.isNotEmpty) throw failFetch.removeAt(0);
    return reminder;
  }

  @override
  Future<SafetyReminder> update({
    required bool enabled,
    required ReminderInterval interval,
  }) async {
    updates.add((enabled: enabled, interval: interval));
    await updateGate?.future;
    if (failUpdate.isNotEmpty) throw failUpdate.removeAt(0);
    // Like the server: history (last check-in) is kept, and a save leaves
    // a saved reminder (`configured: true` when the flag is sent).
    return reminder = serverReminder(
      enabled: enabled,
      configured: reminder.configured == null ? null : true,
      interval: interval,
      last: reminder.lastCheckInAt,
    );
  }

  @override
  Future<SafetyCheckInResult> checkIn({required String checkInUuid}) async {
    checkInUuids.add(checkInUuid);
    await checkInGate?.future;
    if (failCheckIn.isNotEmpty) throw failCheckIn.removeAt(0);
    final replayed = !_recorded.add(checkInUuid);
    final now = DateTime.now();
    if (!replayed) {
      reminder = serverReminder(
        configured: reminder.configured,
        interval: reminder.interval,
        last: now,
        next: now.add(reminder.interval.duration),
      );
    }
    return SafetyCheckInResult(
      reminder: reminder,
      checkInId: '901',
      checkInUuid: checkInUuid,
      checkedInAt: reminder.lastCheckInAt ?? now,
      replayed: replayed,
    );
  }
}

class FakeConnectivitySignal implements ConnectivitySignal {
  final controller = StreamController<bool>.broadcast();

  @override
  Stream<bool> get onChanged => controller.stream;
}

const offline = NetworkException('Unable to reach the server.');
const notDeployed = ServerException('Not Found', statusCode: 404);
const reminderOff = ServerException('Safety reminder is off.', statusCode: 409);
const expired = UnauthorizedException('Unauthenticated.', statusCode: 401);

/// Overrides that put the Safety Reminder on [remote], with no waiting
/// between retries.
List<Override> safetyReminderOverrides(
  FakeSafetyReminderRemote remote, {
  ConnectivitySignal? connectivity,
}) => [
  safetyReminderRemoteDataSourceProvider.overrideWithValue(remote),
  safetyReminderRetryPolicyProvider.overrideWithValue(
    RetryPolicy(sleep: (_) async {}),
  ),
  connectivitySignalProvider.overrideWithValue(
    connectivity ?? FakeConnectivitySignal(),
  ),
];
