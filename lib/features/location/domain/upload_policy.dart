import 'dart:math';

/// The last fix the server accepted.
class SentFix {
  const SentFix({
    required this.latitude,
    required this.longitude,
    required this.sentAt,
  });

  final double latitude;
  final double longitude;
  final DateTime sentAt;
}

/// Decides whether a new GPS fix is worth uploading — the adaptive part of
/// continuous tracking. The device stream delivers a fix about every
/// [LocationTrackingConfig] interval; this keeps uploads to:
///  * moving, app in the foreground: at most one per [foregroundInterval]
///    (~10-15 s);
///  * moving, app in the background / screen locked: at most one per
///    [backgroundInterval] (~30-60 s);
///  * stationary (within [stationaryRadiusMeters] of the last sent fix, or
///    within its accuracy): one heartbeat per [stationaryInterval], so
///    family members still see a fresh "last updated" time.
/// Pure and clock-free, so it is unit-tested directly.
class UploadPolicy {
  const UploadPolicy({
    this.foregroundInterval = const Duration(seconds: 12),
    this.backgroundInterval = const Duration(seconds: 45),
    this.stationaryInterval = const Duration(minutes: 3),
    this.stationaryRadiusMeters = 20,
  });

  final Duration foregroundInterval;
  final Duration backgroundInterval;
  final Duration stationaryInterval;
  final double stationaryRadiusMeters;

  bool shouldUpload({
    required SentFix? last,
    required double latitude,
    required double longitude,
    required double accuracy,
    required DateTime now,
    required bool inForeground,
    DateTime? lastAttemptAt,
    DateTime? notBefore,
  }) {
    if (notBefore != null && now.isBefore(notBefore)) return false;
    final minimum = inForeground ? foregroundInterval : backgroundInterval;
    // Failed attempts (e.g. offline) are spaced out like successful ones.
    if (lastAttemptAt != null && now.difference(lastAttemptAt) < minimum) {
      return false;
    }
    if (last == null) return true;
    final elapsed = now.difference(last.sentAt);
    if (elapsed < minimum) return false;

    // A fix inside its own error radius of the last one is not movement.
    final radius = max(stationaryRadiusMeters, min(accuracy, 100.0));
    final moved = distanceMeters(
      last.latitude,
      last.longitude,
      latitude,
      longitude,
    );
    if (moved < radius) return elapsed >= stationaryInterval;
    return true;
  }
}

/// Great-circle distance (haversine), in metres.
double distanceMeters(double lat1, double lng1, double lat2, double lng2) {
  const earthRadius = 6371000.0;
  double rad(double degrees) => degrees * pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLng = rad(lng2 - lng1);
  final a =
      sin(dLat / 2) * sin(dLat / 2) +
      cos(rad(lat1)) * cos(rad(lat2)) * sin(dLng / 2) * sin(dLng / 2);
  return 2 * earthRadius * atan2(sqrt(a), sqrt(1 - a));
}
