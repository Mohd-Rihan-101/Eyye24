import 'location_update.dart';

/// Where a queued event stands. Kept in the database.
///
/// There is deliberately no persisted "in progress" state: an event being
/// sent stays [pending] until the server acknowledges it, so a crash or a
/// process kill mid-request simply leaves it pending — it is re-sent (with
/// the same `event_uuid`) on the next sync, never lost.
enum QueuedEventState {
  /// Waiting to be sent (also while a request for it is in flight).
  pending,

  /// The server refused this single event as invalid (HTTP 422 for a batch
  /// of one). Kept — never silently deleted — but not retried; purged by
  /// the retention policy or the privacy rules (Stop sharing / logout).
  rejected,
}

/// One GPS fix waiting in the offline queue, exactly as captured.
///
/// [eventUuid] and [recordedAt] are fixed at capture time and never
/// regenerated: every retry sends the same values, so the backend can
/// de-duplicate a retry whose first attempt actually succeeded.
class QueuedLocationEvent {
  const QueuedLocationEvent({
    this.id,
    required this.userId,
    required this.deviceId,
    required this.eventUuid,
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.recordedAt,
    required this.createdAt,
    this.speed,
    this.heading,
    this.batteryLevel,
    this.state = QueuedEventState.pending,
    this.attempts = 0,
    this.lastAttemptAt,
    this.lastError,
  });

  /// Row id (insertion order). Null before it is stored.
  final int? id;

  /// The signed-in account that captured it. Events are only ever sent
  /// with that same account's token.
  final int userId;
  final String deviceId;
  final String eventUuid;
  final double latitude;
  final double longitude;
  final double accuracy;
  final double? speed;
  final double? heading;
  final int? batteryLevel;

  /// The GPS fix time, UTC. Never replaced by the upload time.
  final DateTime recordedAt;

  /// When it was queued (diagnostics / retention only).
  final DateTime createdAt;
  final QueuedEventState state;

  /// How many sends were attempted without an acknowledgement.
  final int attempts;
  final DateTime? lastAttemptAt;

  /// A short error CATEGORY (e.g. `network`, `server_503`) — never a
  /// message or a body, so no coordinates or tokens end up stored here.
  final String? lastError;

  factory QueuedLocationEvent.capture({
    required int userId,
    required LocationUpdate update,
    required DateTime now,
  }) => QueuedLocationEvent(
    userId: userId,
    deviceId: update.deviceId,
    eventUuid: update.eventUuid,
    latitude: update.latitude,
    longitude: update.longitude,
    accuracy: update.accuracy,
    speed: update.speed,
    heading: update.heading,
    batteryLevel: update.batteryLevel,
    recordedAt: update.recordedAt.toUtc(),
    createdAt: now.toUtc(),
  );

  /// The original payload, for `POST /locations/update` or one item of
  /// `POST /locations/batch`.
  LocationUpdate toUpdate() => LocationUpdate(
    deviceId: deviceId,
    eventUuid: eventUuid,
    latitude: latitude,
    longitude: longitude,
    accuracy: accuracy,
    speed: speed,
    heading: heading,
    batteryLevel: batteryLevel,
    recordedAt: recordedAt,
  );
}
