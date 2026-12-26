import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../data/sos_location_remote_data_source.dart';
import '../../domain/sos_alert.dart';
import '../../domain/sos_backend_contract.dart';
import '../../domain/sos_live_location.dart';
import 'own_active_sos_controller.dart' show isOwnSosGone;
import 'sos_api_providers.dart';
import 'sos_live_controllers.dart';

class SosLiveLocationState {
  const SosLiveLocationState({
    this.location,
    this.hasLoaded = false,
    this.serverSaysStale = false,
    this.refreshError,
    this.isRefreshing = false,
  });

  /// The newest position received. Kept when a refresh fails and after the
  /// alert is resolved ("last known"); dropped when access is lost.
  final SosLocationPoint? location;

  /// The server has answered at least once. With no [location]: nothing has
  /// been received from the sender's phone.
  final bool hasLoaded;

  /// The server's `is_stale` from the latest successful refresh.
  final bool serverSaysStale;

  /// Why the latest refresh failed; null after a successful one.
  final Object? refreshError;
  final bool isRefreshing;
}

/// Where the sender of one SOS is now, for the SOS alert screen: the newest
/// position of `GET /families/{f}/sos/{s}/locations`.
///
/// Loads nothing by itself: the screen calls [refresh] on open and on its
/// timer; one runs at a time, and only while the alert ([sosAlertProvider])
/// is active. `tracking-status` is asked first and the trail only when it
/// has a newer position.
///
/// A `403` means "resolved" or "no longer a member", so the SOS details are
/// loaded to tell which: resolved keeps the last position, lost access
/// drops it. The state belongs to the signed-in user and is rebuilt when
/// the account changes.
class SosLiveLocationController extends Notifier<SosLiveLocationState> {
  SosLiveLocationController(this.key);

  final SosAlertKey key;

  /// Identifies the current [build]; work started under an older one must
  /// not touch state.
  Object _session = Object();

  /// The trail's last page as last seen; the newest position is there.
  int _page = 1;

  @override
  SosLiveLocationState build() {
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    ref.watch(sosLocationRemoteDataSourceProvider);
    _session = Object();
    _page = 1;
    // Access lost, however it was noticed: forget where the sender was.
    ref.listen(sosAlertProvider(key), (_, next) {
      if (next.alert != null || next.isLoading) return;
      _session = Object();
      _page = 1;
      state = const SosLiveLocationState();
    });
    return const SosLiveLocationState();
  }

  bool get _alertIsActive =>
      ref.read(sosAlertProvider(key)).alert?.isActive ?? false;

  Future<void> refresh() async {
    final remote = ref.read(sosLocationRemoteDataSourceProvider);
    if (remote == null || state.isRefreshing || !_alertIsActive) return;
    final session = _session;
    bool stale() => !ref.mounted || !identical(session, _session);
    final previous = state;
    state = SosLiveLocationState(
      location: previous.location,
      hasLoaded: previous.hasLoaded,
      serverSaysStale: previous.serverSaysStale,
      refreshError: previous.refreshError,
      isRefreshing: true,
    );

    SosLiveLocationState failed(Object error) => SosLiveLocationState(
      location: previous.location,
      hasLoaded: previous.hasLoaded,
      serverSaysStale: previous.serverSaysStale,
      refreshError: error,
    );

    try {
      final status = await remote.fetchTrackingStatus(
        familyId: key.familyId,
        sosId: key.sosId,
      );
      if (stale()) return;
      if (status.status == SosStatus.resolved) {
        // Only the sender still gets an answer after the resolve.
        await _checkAlert();
        if (stale()) return;
        state = SosLiveLocationState(
          location: previous.location,
          hasLoaded: previous.hasLoaded,
        );
        return;
      }
      final newest = status.lastRecordedAt;
      var location = previous.location;
      if (newest != null && newest != location?.recordedAt) {
        location = await _fetchNewest(remote) ?? location;
        if (stale()) return;
      }
      state = SosLiveLocationState(
        location: location,
        hasLoaded: true,
        serverSaysStale: status.isStale,
      );
    } catch (error) {
      if (stale()) return;
      if (isSosSessionExpired(error)) {
        state = failed(error);
        // As every other read: a dead session signs the user out.
        try {
          await ref.read(authSessionProvider.notifier).expireSession();
        } catch (_) {}
        return;
      }
      if (isOwnSosGone(error)) {
        final stillActive = await _checkAlert();
        if (stale()) return;
        if (!stillActive) {
          // Resolved: the last position stays. (Lost access never gets
          // here: the listener in [build] already dropped everything.)
          state = SosLiveLocationState(
            location: previous.location,
            hasLoaded: previous.hasLoaded,
          );
          return;
        }
      }
      state = failed(error);
    }
  }

  /// Reloads the SOS details. False only when they now say it is over;
  /// true when it is still active or could not be checked.
  Future<bool> _checkAlert() async {
    await ref.read(sosAlertProvider(key).notifier).load();
    return ref.mounted && _alertIsActive;
  }

  /// The newest position of the trail: the last one of its last page. The
  /// page seen last time is asked first; when the trail has grown (or
  /// shrunk) past it, the page the server names is asked once.
  Future<SosLocationPoint?> _fetchNewest(
    SosLocationRemoteDataSource remote,
  ) async {
    Future<SosTrailPage> fetch(int page) => remote.fetchTrailPage(
      familyId: key.familyId,
      sosId: key.sosId,
      page: page,
    );
    final asked = _page;
    var page = await fetch(asked);
    if (page.lastPage != asked) {
      final last = page.lastPage;
      page = await fetch(last);
      if (ref.mounted) _page = last;
    }
    return page.newest;
  }
}

final sosLiveLocationProvider = NotifierProvider.autoDispose
    .family<SosLiveLocationController, SosLiveLocationState, SosAlertKey>(
      SosLiveLocationController.new,
    );

/// Fixed text for a failed live-location refresh. Never the server's own.
String describeSosLiveLocationError(Object error, {required bool hasLocation}) {
  final reason = switch (error) {
    NetworkException() ||
    RequestTimeoutException() => 'Check your internet connection. ',
    _ => '',
  };
  return hasLocation
      ? 'Could not refresh. ${reason}Showing the last location received.'
      : 'Could not load the live location. ${reason}Try again.';
}
