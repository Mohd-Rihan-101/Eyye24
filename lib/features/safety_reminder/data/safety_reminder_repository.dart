import '../../../core/network/retry_policy.dart';
import '../domain/safety_reminder.dart';
import 'safety_reminder_local_store.dart';
import 'safety_reminder_remote_data_source.dart';

/// Server calls for the Safety Reminder plus the on-device copies they
/// need ([SafetyReminderLocalStore]): every state the server returns is
/// cached for offline display, and a check-in is saved on the device
/// BEFORE it is sent, so a request cut off by a lost connection or a killed
/// app is retried later with the same `check_in_uuid`.
///
/// Errors are the data source's `AppException`s, unchanged; the notifier
/// decides what each one means for the user.
class SafetyReminderRepository {
  SafetyReminderRepository({
    required this._remote,
    required this._local,
    RetryPolicy retryPolicy = const RetryPolicy(),
  }) : _retry = retryPolicy;

  final SafetyReminderRemoteDataSource _remote;
  final SafetyReminderLocalStore _local;
  final RetryPolicy _retry;

  Future<SafetyReminder> fetch(int userId) async {
    final reminder = await _remote.fetch();
    await _local.writeCached(userId, reminder);
    return reminder;
  }

  /// The last state the server returned for [userId], if any.
  Future<SafetyReminder?> cached(int userId) => _local.readCached(userId);

  Future<SafetyReminder> update(
    int userId, {
    required bool enabled,
    required ReminderInterval interval,
  }) async {
    final reminder = await _remote.update(enabled: enabled, interval: interval);
    await _local.writeCached(userId, reminder);
    return reminder;
  }

  /// The check-in waiting to be sent, if any.
  Future<PendingCheckIn?> pending(int userId) => _local.readPending(userId);

  /// Sends [checkIn], retrying transient failures (no connection, timeouts,
  /// `429`, `502`-`504`) with the SAME uuid; the endpoint is idempotent per
  /// uuid, so a retry can never record a second check-in. On success the
  /// queued copy is removed. On failure it stays queued: call
  /// [discardPending] when the failure is final.
  Future<SafetyCheckInResult> sendCheckIn(
    int userId,
    PendingCheckIn checkIn,
  ) async {
    await _local.writePending(userId, checkIn);
    final result = await _retry.run(
      () => _remote.checkIn(checkInUuid: checkIn.uuid),
      idempotent: true,
    );
    await _local.clearPending(userId);
    await _local.writeCached(userId, result.reminder);
    return result;
  }

  Future<void> discardPending(int userId) => _local.clearPending(userId);
}
