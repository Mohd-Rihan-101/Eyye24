import '../../domain/location_access.dart';
import '../../domain/location_tracking_status.dart';

/// What an Enable / Stop request ended with — the screen reacts to it
/// (e.g. offers "Open settings" for [permissionDeniedForever]).
enum TrackingActionResult {
  success,

  /// The user did not grant location permission (can be asked again).
  permissionDenied,

  /// Permanently denied: only the app's system settings can grant it.
  permissionDeniedForever,

  /// Location services (GPS) are off for the device.
  serviceDisabled,

  /// `POST /devices/register` has not succeeded for this installation, so
  /// the backend would reject uploads.
  deviceNotRegistered,

  /// The backend rejected or could not be reached —
  /// [LocationTrackingState.actionError] explains.
  failed,

  /// Another request is in flight, or nobody is signed in.
  ignored,
}

class LocationTrackingState {
  const LocationTrackingState({
    this.server,
    this.isLoadingStatus = false,
    this.statusError,
    this.isBusy = false,
    this.actionError,
    this.isRunning = false,
    this.access = LocationAccess.unknown,
    this.consentedOnThisDevice = false,
    this.lastUploadAt,
    this.uploadError,
  });

  /// The backend's status (`GET /locations/me/status`); null until loaded.
  final LocationTrackingStatus? server;
  final bool isLoadingStatus;

  /// Loading the status failed (the switch then shows "unknown", never
  /// "off").
  final String? statusError;

  /// An Enable / Stop request is in flight.
  final bool isBusy;
  final String? actionError;

  /// The position stream (and its foreground service) runs on this device.
  final bool isRunning;
  final LocationAccess access;

  /// The user turned sharing on from THIS installation (kept per user on
  /// the device). Tracking only resumes automatically after an app restart
  /// when this is true — never just because another device enabled it.
  final bool consentedOnThisDevice;

  /// The last time the backend accepted a location from this device.
  final DateTime? lastUploadAt;

  /// The last upload failed (e.g. offline); the next fix is tried again.
  final String? uploadError;

  bool get serverTrackingEnabled => server?.isTracking == true;

  /// Tracking is on for the account and this device is sending.
  bool get isSharingLive => isRunning && serverTrackingEnabled;

  /// On for the account, consented here, but this device can't send right
  /// now (permission revoked, GPS off, ...).
  bool get isPaused =>
      serverTrackingEnabled && consentedOnThisDevice && !isRunning;

  LocationTrackingState copyWith({
    LocationTrackingStatus? server,
    bool clearServer = false,
    bool? isLoadingStatus,
    String? statusError,
    bool clearStatusError = false,
    bool? isBusy,
    String? actionError,
    bool clearActionError = false,
    bool? isRunning,
    LocationAccess? access,
    bool? consentedOnThisDevice,
    DateTime? lastUploadAt,
    String? uploadError,
    bool clearUploadError = false,
  }) {
    return LocationTrackingState(
      server: clearServer ? null : (server ?? this.server),
      isLoadingStatus: isLoadingStatus ?? this.isLoadingStatus,
      statusError: clearStatusError ? null : (statusError ?? this.statusError),
      isBusy: isBusy ?? this.isBusy,
      actionError: clearActionError ? null : (actionError ?? this.actionError),
      isRunning: isRunning ?? this.isRunning,
      access: access ?? this.access,
      consentedOnThisDevice:
          consentedOnThisDevice ?? this.consentedOnThisDevice,
      lastUploadAt: lastUploadAt ?? this.lastUploadAt,
      uploadError: clearUploadError ? null : (uploadError ?? this.uploadError),
    );
  }
}
