import '../../domain/member_location.dart';
import 'location_time.dart';

/// How current a member's saved location is.
enum LocationFreshness {
  /// Recorded less than a minute ago.
  justUpdated,

  /// Recorded within [locationFreshThreshold].
  recent,

  /// Older than [locationFreshThreshold], or the server says `is_stale`, or
  /// the record has no time. Still shown, but never as current.
  outdated,

  /// No usable position at all.
  unavailable,
}

/// A location older than this is "may be outdated".
///
/// Why 10 minutes: a sharing phone uploads about every 12 s in the
/// foreground, every 45 s in the background, and at least every 3 minutes
/// while stationary (UploadPolicy). Ten minutes is more than three missed
/// heartbeats — the phone has almost certainly stopped sending.
const locationFreshThreshold = Duration(minutes: 10);

/// Uses only the backend's own `recorded_at` and `is_stale`: nothing is
/// refreshed or assumed locally. The server's `is_stale: true` always wins;
/// a missing time is never treated as fresh.
LocationFreshness freshnessOf(
  MemberLocation? location,
  DateTime now, {
  Duration threshold = locationFreshThreshold,
}) {
  if (location == null || !location.hasCoordinates) {
    return LocationFreshness.unavailable;
  }
  final recordedAt = location.recordedAt;
  if (recordedAt == null || location.isStale == true) {
    return LocationFreshness.outdated;
  }
  final age = now.difference(recordedAt);
  if (age > threshold) return LocationFreshness.outdated;
  // A slightly negative age is server/phone clock skew, not the future.
  if (age < const Duration(minutes: 1)) return LocationFreshness.justUpdated;
  return LocationFreshness.recent;
}

/// "Just updated", "Updated 4 min ago", "Location may be outdated" or
/// "Location unavailable".
String freshnessLabel(
  LocationFreshness freshness,
  MemberLocation? location,
  DateTime now,
) {
  switch (freshness) {
    case LocationFreshness.justUpdated:
      return 'Just updated';
    case LocationFreshness.recent:
      return 'Updated ${now.difference(location!.recordedAt!).inMinutes} '
          'min ago';
    case LocationFreshness.outdated:
      return 'Location may be outdated';
    case LocationFreshness.unavailable:
      return 'Location unavailable';
  }
}

/// "Last seen Today, 3:25 PM" for an outdated location, so its age is
/// explicit; null when there is no time to show.
String? lastSeenLabel(MemberLocation? location, DateTime now) {
  final at = location?.recordedAt;
  return at == null ? null : 'Last seen ${formatUpdatedAgo(at, now: now)}';
}
