import 'location_json.dart';

/// A saved location: the signed-in user's (`GET /locations/me`), one
/// member's (`GET /families/{f}/members/{m}/location`), or an entry of
/// `GET /families/{f}/locations`.
///
/// The location fields are the documented upload fields (`latitude`,
/// `longitude`, `accuracy`, `speed`, `heading`, `battery_level`,
/// `recorded_at`), read at the entry level or from a nested object (e.g.
/// `{"user": {...}, "location": {...}}`). The person is identified by
/// `user_id` or `user.id` — the account id the member routes take. Values
/// the server did not send stay null; [hasCoordinates] is false for an
/// entry without a usable position, which is shown as "no location yet",
/// never placed on the map.
class MemberLocation {
  const MemberLocation({
    this.userId,
    this.name,
    this.profilePhoto,
    this.latitude,
    this.longitude,
    this.accuracy,
    this.speed,
    this.heading,
    this.batteryLevel,
    this.recordedAt,
    this.isStale,
  });

  final String? userId;
  final String? name;
  final String? profilePhoto;
  final double? latitude;
  final double? longitude;

  /// Metres.
  final double? accuracy;

  /// Metres per second.
  final double? speed;

  /// Degrees.
  final double? heading;

  /// 0-100.
  final int? batteryLevel;
  final DateTime? recordedAt;
  final bool? isStale;

  bool get hasCoordinates {
    final lat = latitude;
    final lng = longitude;
    return lat != null &&
        lng != null &&
        lat >= -90 &&
        lat <= 90 &&
        lng >= -180 &&
        lng <= 180;
  }

  /// Parses one location object. Returns null for a null / non-object
  /// [data] (no location saved yet).
  static MemberLocation? tryParse(Object? data) {
    if (data is! Map) return null;
    final rawUser = data['user'];
    final user = rawUser is Map ? rawUser : const {};
    return MemberLocation(
      userId: readId(data['user_id']) ?? readId(user['id']),
      name: readText(data['name']) ?? readText(user['name']),
      profilePhoto:
          readText(data['profile_photo']) ?? readText(user['profile_photo']),
      latitude: readDouble(lookupField(data, 'latitude')),
      longitude: readDouble(lookupField(data, 'longitude')),
      accuracy: readDouble(lookupField(data, 'accuracy')),
      speed: readDouble(lookupField(data, 'speed')),
      heading: readDouble(lookupField(data, 'heading')),
      batteryLevel: readInt(lookupField(data, 'battery_level')),
      recordedAt:
          readDate(lookupField(data, 'recorded_at')) ??
          readDate(lookupField(data, 'last_recorded_at')),
      isStale: readBool(lookupField(data, 'is_stale')),
    );
  }

  /// The entries of `GET /families/{f}/locations`: `data` itself when it is
  /// a list, else the first list inside it (e.g. `data.locations`). Entries
  /// that are not objects are skipped.
  static List<MemberLocation> listFromData(Object? data) {
    final list = switch (data) {
      List l => l,
      Map m => m.values.whereType<List>().firstOrNull,
      _ => null,
    };
    if (list == null) {
      if (data == null) return const [];
      throw const FormatException('Family locations are not a list.');
    }
    return [for (final entry in list) ?MemberLocation.tryParse(entry)];
  }
}
