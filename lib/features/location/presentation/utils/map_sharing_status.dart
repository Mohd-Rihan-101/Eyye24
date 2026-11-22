import '../../domain/location_access.dart';
import '../../domain/location_sharing_settings.dart';
import '../providers/location_tracking_state.dart';

/// The device side: can this phone produce a location at all?
enum DeviceLocationState {
  ready,
  approximateOnly,
  gpsOff,
  permissionDenied,
  settingsBlocked,
  unknown,
}

/// This phone's tracking, as the tracking controller knows it.
enum TrackingPhase {
  /// The device stream runs and the server has tracking on.
  active,

  /// Chosen on this phone and on at the server, but not running (GPS off,
  /// permission gone, settings blocked).
  paused,

  /// On for the account, but never started on this phone.
  onElsewhere,

  /// Off.
  off,

  /// Loading the server status for the first time.
  checking,

  /// The server status could not be loaded.
  unknown,
}

/// The four things that decide who sees what, kept apart — they are
/// independent and must not be merged into one "on/off":
///  1. [device]: GPS and permission on this phone;
///  2. [tracking]: whether this phone is sending;
///  3. [globalSharing]: the account-wide sharing preference;
///  4. [familySharing]: this family's own sharing consent.
/// Null for 3/4 means "not loaded" — never assumed.
class MapSharingStatus {
  const MapSharingStatus({
    required this.device,
    required this.tracking,
    required this.globalSharing,
    required this.familySharing,
  });

  factory MapSharingStatus.from(
    LocationTrackingState tracking,
    LocationSharingSettings? sharing,
    String familyId,
  ) {
    final access = tracking.access;
    final device = switch (access.status) {
      LocationAccessStatus.granted when !access.precise =>
        DeviceLocationState.approximateOnly,
      LocationAccessStatus.granted => DeviceLocationState.ready,
      LocationAccessStatus.serviceDisabled => DeviceLocationState.gpsOff,
      LocationAccessStatus.denied || LocationAccessStatus.deniedForever =>
        DeviceLocationState.permissionDenied,
      LocationAccessStatus.settingsBlocked =>
        DeviceLocationState.settingsBlocked,
      LocationAccessStatus.unavailable => DeviceLocationState.unknown,
    };
    final TrackingPhase phase;
    if (tracking.isSharingLive) {
      phase = TrackingPhase.active;
    } else if (tracking.isPaused) {
      phase = TrackingPhase.paused;
    } else if (tracking.serverTrackingEnabled) {
      phase = TrackingPhase.onElsewhere;
    } else if (tracking.server == null && tracking.isLoadingStatus) {
      phase = TrackingPhase.checking;
    } else if (tracking.server == null && tracking.statusError != null) {
      phase = TrackingPhase.unknown;
    } else {
      phase = TrackingPhase.off;
    }
    return MapSharingStatus(
      device: device,
      tracking: phase,
      globalSharing: sharing?.sharingEnabled,
      familySharing: sharing?.isSharedWith(familyId),
    );
  }

  final DeviceLocationState device;
  final TrackingPhase tracking;
  final bool? globalSharing;
  final bool? familySharing;

  /// Only true when every condition is confirmed. Never assumed from
  /// tracking alone.
  bool get familyCanSeeNewLocations =>
      tracking == TrackingPhase.active &&
      globalSharing == true &&
      familySharing == true;

  /// Tracking runs, but this family is cut off by a sharing switch: the
  /// screen must warn rather than imply the family sees the user.
  bool get hiddenFromThisFamily =>
      tracking == TrackingPhase.active &&
      (globalSharing == false || familySharing == false);
}
