import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../location/domain/location_tracking_status.dart';
import '../../../location/domain/member_location.dart';
import '../../../location/presentation/providers/location_providers.dart';

/// Who Lost Phone tracks: a member's account ID and the circles the user
/// shares with them, in Safe Circle list order.
@immutable
class MemberTrackTarget {
  const MemberTrackTarget({required this.userId, required this.circleIds});

  final String userId;
  final List<String> circleIds;

  @override
  bool operator ==(Object other) =>
      other is MemberTrackTarget &&
      other.userId == userId &&
      listEquals(other.circleIds, circleIds);

  @override
  int get hashCode => Object.hash(userId, Object.hashAll(circleIds));
}

enum MemberTrackPhase {
  /// First load, nothing to show yet.
  loading,

  /// [MemberTrackState.location] has a usable position.
  located,

  /// The member shares with the user, but has no saved location yet.
  noLocation,

  /// Every shared circle refused (403): the member's sharing is off for the
  /// user. No location is kept in this phase.
  sharingOff,

  /// The first load failed; nothing to show.
  error,
}

class MemberTrackState {
  const MemberTrackState({
    this.phase = MemberTrackPhase.loading,
    this.location,
    this.status,
    this.refreshError,
    this.isRefreshing = false,
  });

  final MemberTrackPhase phase;

  /// Only in [MemberTrackPhase.located] (and [MemberTrackPhase.noLocation]
  /// when the server sent an entry without coordinates).
  final MemberLocation? location;

  /// `.../tracking-status` from the same circle, when it loaded.
  final LocationTrackingStatus? status;

  /// The latest load failed. In [MemberTrackPhase.error] it is why there is
  /// nothing; otherwise the previous answer is still shown.
  final Object? refreshError;

  final bool isRefreshing;
}

/// Whether [error] is the backend refusing to show a member's location
/// (`LocationController::canSee`: not shared, tracking off, or not in that
/// circle).
bool isLocationNotShared(Object? error) =>
    error is UnauthorizedException && error.statusCode == 403;

/// One member's live location for Lost Phone, from the existing member
/// endpoints: `GET /families/{f}/members/{userId}/location` and
/// `.../tracking-status`.
///
/// The backend decides visibility. A person can be in several of the
/// user's circles and share in only some of them, so the circles are tried
/// in order (the last one that worked first) until one answers; only when
/// every one of them refuses is the member's sharing "off". A refusal
/// always drops the location already shown.
///
/// [refresh] is called by the screen, on open and on its timer; one runs at
/// a time. The state belongs to the signed-in user and is rebuilt when the
/// account changes.
class MemberTrackController extends Notifier<MemberTrackState> {
  MemberTrackController(this.target);

  final MemberTrackTarget target;

  /// The circle that answered last; tried first next time.
  String? _circleId;

  /// Identifies the current [build]; work started under an older one must
  /// not touch state.
  Object _session = Object();

  @override
  MemberTrackState build() {
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    _session = Object();
    _circleId = null;
    return const MemberTrackState();
  }

  Future<void> refresh() async {
    if (state.isRefreshing) return;
    final session = _session;
    bool stale() => !ref.mounted || !identical(session, _session);
    state = MemberTrackState(
      phase: state.phase,
      location: state.location,
      status: state.status,
      refreshError: state.refreshError,
      isRefreshing: true,
    );
    try {
      final result = await _load();
      if (stale()) return;
      state = switch (result) {
        null => const MemberTrackState(phase: MemberTrackPhase.sharingOff),
        (location: final location, status: final status) => MemberTrackState(
          phase: location != null && location.hasCoordinates
              ? MemberTrackPhase.located
              : MemberTrackPhase.noLocation,
          location: location,
          status: status,
        ),
      };
    } catch (error) {
      if (stale()) return;
      if (error is UnauthorizedException && error.statusCode == 401) {
        // As every other read: a dead session signs the user out.
        await ref.read(authSessionProvider.notifier).expireSession();
        if (stale()) return;
      }
      state = MemberTrackState(
        phase: state.phase == MemberTrackPhase.loading
            ? MemberTrackPhase.error
            : state.phase,
        location: state.location,
        status: state.status,
        refreshError: error,
      );
    }
  }

  /// The member's location and status from the first circle that lets the
  /// user see them, or null when every circle refuses.
  Future<({MemberLocation? location, LocationTrackingStatus? status})?>
  _load() async {
    final remote = ref.read(locationRemoteDataSourceProvider);
    final circles = [
      ?_circleId,
      for (final id in target.circleIds)
        if (id != _circleId) id,
    ];
    for (final circleId in circles) {
      final MemberLocation? location;
      try {
        location = await remote.fetchMemberLocation(
          familyId: circleId,
          userId: target.userId,
        );
      } catch (error) {
        if (isLocationNotShared(error)) continue;
        rethrow;
      }
      _circleId = circleId;
      LocationTrackingStatus? status;
      try {
        status = await remote.fetchMemberTrackingStatus(
          familyId: circleId,
          userId: target.userId,
        );
      } catch (error) {
        // Sharing turned off between the two calls: hide the location too.
        if (isLocationNotShared(error)) {
          _circleId = null;
          return null;
        }
        if (error is UnauthorizedException && error.statusCode == 401) {
          rethrow;
        }
        // Optional details; the location itself loaded.
      }
      return (location: location, status: status);
    }
    _circleId = null;
    return null;
  }
}

final memberTrackProvider = NotifierProvider.autoDispose
    .family<MemberTrackController, MemberTrackState, MemberTrackTarget>(
      MemberTrackController.new,
    );
