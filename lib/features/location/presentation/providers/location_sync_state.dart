/// Where sending stands, for the UI.
enum SyncPhase {
  /// Nothing waiting, or waiting for the next event.
  idle,

  /// A request is in flight.
  syncing,

  /// The last attempt failed (offline, timeout, server error); the next
  /// one is scheduled ([LocationSyncState.nextRetryAt]) or waits for the
  /// network to come back.
  waitingToRetry,

  /// The server rejected the session (401): nothing is sent until the same
  /// user signs in again. Their events stay queued on this phone.
  authRequired,
}

/// A problem saving NEW locations on the phone. Independent of [SyncPhase]:
/// "storage is full" must stay visible while sends keep being retried.
enum StorageIssue {
  /// The per-user queue limit is reached: new locations are not saved.
  full,

  /// The local database could not be written (e.g. no free space).
  unavailable,
}

class LocationSyncState {
  const LocationSyncState({
    this.phase = SyncPhase.idle,
    this.storageIssue,
    this.pendingCount = 0,
    this.rejectedCount = 0,
    this.lastSuccessAt,
    this.nextRetryAt,
    this.serverRefusals = 0,
  });

  final SyncPhase phase;
  final StorageIssue? storageIssue;

  /// Events of the signed-in user on this phone not yet acknowledged.
  final int pendingCount;

  /// Events the server refused as invalid (kept, not retried).
  final int rejectedCount;

  /// The last time the server acknowledged events. Only ever set after a
  /// 2xx — never optimistically.
  final DateTime? lastSuccessAt;
  final DateTime? nextRetryAt;

  /// Increments when the server refuses uploads in a way that may mean the
  /// account's tracking changed (403 / 404 / 422). The tracking controller
  /// re-reads the server status when it changes.
  final int serverRefusals;

  bool get allSent => pendingCount == 0;

  LocationSyncState copyWith({
    SyncPhase? phase,
    StorageIssue? storageIssue,
    bool clearStorageIssue = false,
    int? pendingCount,
    int? rejectedCount,
    DateTime? lastSuccessAt,
    DateTime? nextRetryAt,
    bool clearNextRetry = false,
    int? serverRefusals,
  }) => LocationSyncState(
    phase: phase ?? this.phase,
    storageIssue: clearStorageIssue
        ? null
        : (storageIssue ?? this.storageIssue),
    pendingCount: pendingCount ?? this.pendingCount,
    rejectedCount: rejectedCount ?? this.rejectedCount,
    lastSuccessAt: lastSuccessAt ?? this.lastSuccessAt,
    nextRetryAt: clearNextRetry ? null : (nextRetryAt ?? this.nextRetryAt),
    serverRefusals: serverRefusals ?? this.serverRefusals,
  );
}
