import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../domain/location_access.dart';

/// The device's location provider: permission, services and positions.
///
/// The only place the app talks to `geolocator`, so the tracking controller
/// can be tested with a fake.
abstract class DeviceLocationService {
  /// Current access, without prompting.
  Future<LocationAccess> checkAccess();

  /// Prompts for the foreground location permission when it can still be
  /// requested, then returns the resulting access. Never prompts when
  /// location services are off or the permission is permanently denied.
  Future<LocationAccess> requestAccess();

  /// Continuous positions. On Android this runs geolocator's foreground
  /// service (persistent notification), so updates continue while the
  /// screen is locked or the app is in the background. Listen once; cancel
  /// the subscription to stop the service. Errors with a
  /// [LocationAccessLostException] when access is lost.
  ///
  /// [useLocationManager] (Android) reads the platform LocationManager (GPS)
  /// instead of the Fused Location Provider. Only a fallback: Play services
  /// refuses fused updates while e.g. "Google Location Accuracy" is off,
  /// even though GPS is on.
  Stream<DeviceFix> watchPositions({bool useLocationManager = false});

  /// The phone's most recent cached position, without starting updates or
  /// sending anything; null without permission or when none is cached.
  /// Used only to centre the map on the user.
  Future<DeviceFix?> lastKnownPosition();

  /// One fresh position, for an SOS alert. Never prompts: null at once
  /// without permission or with location services off, and null when no
  /// fix arrives within [timeLimit] or anything fails. A one-shot request:
  /// it does not start, stop or share [watchPositions], and it starts no
  /// foreground service.
  Future<DeviceFix?> currentPosition({required Duration timeLimit});

  Future<bool> openAppSettings();

  Future<bool> openLocationSettings();
}

/// [DeviceLocationService] on `geolocator` (Google's Fused Location
/// Provider on Android, when Play services are present).
class GeolocatorLocationService implements DeviceLocationService {
  const GeolocatorLocationService();

  /// How often the provider is asked for a fix. Uploads are throttled
  /// separately (UploadPolicy); the stream interval cannot change without
  /// restarting the foreground service, which Android 12+ forbids from the
  /// background — so it stays fixed for the whole session.
  static const streamInterval = Duration(seconds: 10);

  @override
  Future<LocationAccess> checkAccess() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const LocationAccess(LocationAccessStatus.serviceDisabled);
      }
      return _fromPermission(await Geolocator.checkPermission());
    } catch (_) {
      return LocationAccess.unknown;
    }
  }

  @override
  Future<LocationAccess> requestAccess() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const LocationAccess(LocationAccessStatus.serviceDisabled);
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      return _fromPermission(permission);
    } on PermissionRequestInProgressException {
      return const LocationAccess(LocationAccessStatus.denied);
    } catch (_) {
      return LocationAccess.unknown;
    }
  }

  Future<LocationAccess> _fromPermission(LocationPermission permission) async {
    switch (permission) {
      case LocationPermission.always:
      case LocationPermission.whileInUse:
        final accuracy = await Geolocator.getLocationAccuracy().catchError(
          (Object _) => LocationAccuracyStatus.unknown,
        );
        return LocationAccess(
          LocationAccessStatus.granted,
          precise: accuracy != LocationAccuracyStatus.reduced,
        );
      case LocationPermission.denied:
        return const LocationAccess(LocationAccessStatus.denied);
      case LocationPermission.deniedForever:
        return const LocationAccess(LocationAccessStatus.deniedForever);
      case LocationPermission.unableToDetermine:
        return LocationAccess.unknown;
    }
  }

  @override
  Stream<DeviceFix> watchPositions({bool useLocationManager = false}) {
    final LocationSettings settings;
    if (defaultTargetPlatform == TargetPlatform.android) {
      settings = AndroidSettings(
        forceLocationManager: useLocationManager,
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
        intervalDuration: streamInterval,
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'EYYE24 is sharing your location',
          notificationText:
              'Your Safe Circle can see your live location. Open EYYE24 to '
              'stop sharing.',
          notificationChannelName: 'Live location sharing',
          notificationIcon: AndroidResource(
            name: 'ic_stat_notification',
            defType: 'drawable',
          ),
          setOngoing: true,
        ),
      );
    } else {
      settings = const LocationSettings(accuracy: LocationAccuracy.high);
    }
    return Geolocator.getPositionStream(
      locationSettings: settings,
    ).map(_toFix).handleError((Object error) {
      throw switch (error) {
        LocationServiceDisabledException() => const LocationAccessLostException(
          LocationAccessStatus.serviceDisabled,
        ),
        PermissionDeniedException() => const LocationAccessLostException(
          LocationAccessStatus.denied,
        ),
        _ => error,
      };
    });
  }

  static DeviceFix _toFix(Position position) => DeviceFix(
    latitude: position.latitude,
    longitude: position.longitude,
    accuracy: position.accuracy,
    timestamp: position.timestamp.toUtc(),
    speed: position.hasSpeed ? position.speed : null,
    heading: position.hasHeading ? position.heading : null,
    isMocked: position.isMocked,
  );

  @override
  Future<DeviceFix?> lastKnownPosition() async {
    try {
      final position = await Geolocator.getLastKnownPosition();
      return position == null ? null : _toFix(position);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<DeviceFix?> currentPosition({required Duration timeLimit}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        return null;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeLimit,
        ),
      ).timeout(timeLimit + const Duration(seconds: 1));
      return _toFix(position);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> openAppSettings() => Geolocator.openAppSettings();

  @override
  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();
}
