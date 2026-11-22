import '../domain/screen_time.dart';
import '../domain/screen_time_access.dart';

/// Uploads Android daily Screen Time snapshots to the backend.
///
/// NOT CONNECTED: the backend has no agreed Screen Time API yet (nothing in
/// docs/), so [NotConnectedScreenTimeSync] is the only implementation and no
/// endpoint is called. When the contract exists, add a remote
/// implementation (see the PROPOSAL in docs/SCREEN_TIME.md) and swap it in
/// at `screenTimeSyncRepositoryProvider`. iOS never syncs usage: Apple
/// keeps iPhone Screen Time reports inside a sandbox EYYE24 cannot read.
abstract interface class ScreenTimeSyncRepository {
  /// False while there is no backend to sync with.
  bool get isAvailable;

  /// Uploads [days] (each with its app breakdown). Throws on failure.
  Future<void> uploadDailySnapshots(List<DailyScreenTime> days);
}

class NotConnectedScreenTimeSync implements ScreenTimeSyncRepository {
  const NotConnectedScreenTimeSync();

  @override
  bool get isAvailable => false;

  @override
  Future<void> uploadDailySnapshots(List<DailyScreenTime> days) =>
      throw UnsupportedError('No Screen Time backend API is available yet.');
}

/// Status shown when sync is not attempted.
ScreenTimeSyncStatus idleSyncStatus(ScreenTimePlatform platform) =>
    ScreenTimeSyncStatus(
      platform == ScreenTimePlatform.ios
          ? ScreenTimeSyncState.unsupportedOnPlatform
          : ScreenTimeSyncState.notConnected,
    );
