import 'location_json.dart';

/// The signed-in user's sharing preferences, from `GET /locations/sharing`.
///
/// Verified against the live backend:
/// ```
/// data: {
///   settings: {tracking_enabled, sharing_enabled, history_enabled},
///   families: [
///     {family_group_id: int, sharing_enabled: bool,
///      consented_at: String, revoked_at: String}, ...
///   ]
/// }
/// ```
/// [sharingEnabled] is `data.settings.sharing_enabled` (global). [families]
/// maps `family_group_id` to that family's `sharing_enabled`. A family with
/// no entry is absent (the backend documents sharing as disabled by
/// default). `consented_at` / `revoked_at` are not used: `sharing_enabled`
/// is the switch's state.
///
/// Another member only sees this user when tracking, global sharing AND
/// that family's sharing are all on.
class LocationSharingSettings {
  const LocationSharingSettings({
    required this.sharingEnabled,
    this.families = const {},
  });

  final bool? sharingEnabled;
  final Map<String, bool> families;

  bool isSharedWith(String familyId) => families[familyId] ?? false;

  factory LocationSharingSettings.fromData(Object? data) {
    if (data is! Map) {
      throw const FormatException('Sharing settings are not an object.');
    }
    final settings = data['settings'];
    final entries = data['families'];
    if (settings is! Map && entries is! List) {
      throw const FormatException('Sharing settings have no known fields.');
    }
    return LocationSharingSettings(
      sharingEnabled: settings is Map
          ? readBool(settings['sharing_enabled'])
          : null,
      families: {
        if (entries is List)
          for (final entry in entries.whereType<Map>())
            ?readId(entry['family_group_id']):
                readBool(entry['sharing_enabled']) ?? false,
      },
    );
  }

  LocationSharingSettings copyWith({
    bool? sharingEnabled,
    Map<String, bool>? families,
  }) => LocationSharingSettings(
    sharingEnabled: sharingEnabled ?? this.sharingEnabled,
    families: families ?? this.families,
  );
}
