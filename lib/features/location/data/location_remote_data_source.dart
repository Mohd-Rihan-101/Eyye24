import 'package:dio/dio.dart';

import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../domain/location_json.dart';
import '../domain/location_sharing_settings.dart';
import '../domain/location_tracking_status.dart';
import '../domain/location_update.dart';
import '../domain/member_location.dart';

/// The Phase 1 live-location endpoints (EYYE24_Location_Tracking_Phase1
/// Postman collection), on the shared authenticated client — the
/// `AuthInterceptor` attaches the Sanctum bearer token; nothing here touches
/// it. The user is identified by that token only: no `user_id` is ever sent.
///
/// Request bodies are exactly the collection's. Response bodies are not
/// documented beyond their field names, so parsing (see `location_json.dart`)
/// reads only those names; an unrecognisable body is a [ServerException],
/// never a guessed value. Request/response bodies are never logged
/// (`LoggingInterceptor`), so coordinates are not either.
abstract class LocationRemoteDataSource {
  /// `GET /locations/me/status`.
  Future<LocationTrackingStatus> fetchMyStatus();

  /// `PATCH /locations/me/status`. A null [sharingEnabled] /
  /// [historyEnabled] (the server never reported it) is left out of the
  /// body rather than sent as a guessed `false`. Returns the updated status
  /// when the
  /// response includes it, else null (the caller then re-fetches).
  Future<LocationTrackingStatus?> updateMyStatus({
    required bool trackingEnabled,
    required bool? sharingEnabled,
    required bool? historyEnabled,
  });

  /// `POST /locations/update`.
  Future<void> uploadLocation(LocationUpdate update);

  /// `POST /locations/batch` with [events] in the given (chronological)
  /// order. Completes only on a 2xx — the only acknowledgement the
  /// documented contract offers; any failure throws the usual
  /// `AppException` and nothing may be treated as accepted.
  Future<void> uploadBatch({
    required String deviceId,
    required List<LocationUpdate> events,
  });

  /// `GET /locations/me`; null until the first successful upload.
  Future<MemberLocation?> fetchMyLocation();

  /// `GET /locations/sharing`.
  Future<LocationSharingSettings> fetchSharing();

  /// `PATCH /locations/sharing`.
  Future<void> updateGlobalSharing({required bool enabled});

  /// `PUT /families/{family}/location-sharing`.
  Future<void> updateFamilySharing({
    required String familyId,
    required bool enabled,
  });

  /// `GET /families/{family}/locations` — only the members the backend
  /// lets this user see.
  Future<List<MemberLocation>> fetchFamilyLocations(String familyId);

  /// `GET /families/{family}/members/{userId}/location`; null when the
  /// member has no saved location. [userId] is the member's account id.
  Future<MemberLocation?> fetchMemberLocation({
    required String familyId,
    required String userId,
  });

  /// `GET /families/{family}/members/{userId}/tracking-status`.
  Future<LocationTrackingStatus> fetchMemberTrackingStatus({
    required String familyId,
    required String userId,
  });
}

class LocationRemoteDataSourceImpl implements LocationRemoteDataSource {
  LocationRemoteDataSourceImpl(this._client);

  final ApiClient _client;

  static final _json = Options(
    headers: {'Accept': 'application/json', 'Content-Type': 'application/json'},
  );

  @override
  Future<LocationTrackingStatus> fetchMyStatus() async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.myLocationStatus,
      options: _json,
    );
    return _parse(() => LocationTrackingStatus.fromData(_data(response.data)));
  }

  @override
  Future<LocationTrackingStatus?> updateMyStatus({
    required bool trackingEnabled,
    required bool? sharingEnabled,
    required bool? historyEnabled,
  }) async {
    final response = await _client.patch<dynamic>(
      ApiEndpoints.myLocationStatus,
      data: {
        'tracking_enabled': trackingEnabled,
        'sharing_enabled': ?sharingEnabled,
        'history_enabled': ?historyEnabled,
      },
      options: _json,
    );
    final data = _data(response.data);
    try {
      return LocationTrackingStatus.fromData(data);
    } on FormatException {
      return null; // Accepted, but without a status body.
    }
  }

  @override
  Future<void> uploadLocation(LocationUpdate update) async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.locationUpdate,
      data: update.toJson(),
      options: _json,
    );
    _data(response.data);
  }

  @override
  Future<void> uploadBatch({
    required String deviceId,
    required List<LocationUpdate> events,
  }) async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.locationBatch,
      data: {
        'device_id': deviceId,
        'locations': [for (final e in events) e.toBatchItemJson()],
      },
      options: _json,
    );
    // Acknowledged only by 204 No Content or a JSON envelope that does not
    // say success:false. Anything else on a 2xx — an HTML captive-portal
    // page, an empty 200 — is ambiguous: NOT acknowledged, so the queue
    // keeps the events and retries (same event_uuids).
    if (response.statusCode == 204) return;
    final body = response.data;
    if (body is! Map) {
      throw const ServerException(
        'The server returned an unexpected response.',
      );
    }
    _data(body);
  }

  @override
  Future<MemberLocation?> fetchMyLocation() async {
    try {
      final response = await _client.get<dynamic>(
        ApiEndpoints.myLocation,
        options: _json,
      );
      return _location(_data(response.data));
    } on ServerException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  @override
  Future<LocationSharingSettings> fetchSharing() async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.locationSharing,
      options: _json,
    );
    return _parse(() => LocationSharingSettings.fromData(_data(response.data)));
  }

  @override
  Future<void> updateGlobalSharing({required bool enabled}) async {
    final response = await _client.patch<dynamic>(
      ApiEndpoints.locationSharing,
      data: {'sharing_enabled': enabled},
      options: _json,
    );
    _data(response.data);
  }

  @override
  Future<void> updateFamilySharing({
    required String familyId,
    required bool enabled,
  }) async {
    final response = await _client.put<dynamic>(
      ApiEndpoints.familyLocationSharing(familyId),
      data: {'sharing_enabled': enabled},
      options: _json,
    );
    _data(response.data);
  }

  @override
  Future<List<MemberLocation>> fetchFamilyLocations(String familyId) async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.familyLocations(familyId),
      options: _json,
    );
    return _parse(() => MemberLocation.listFromData(_data(response.data)));
  }

  @override
  Future<MemberLocation?> fetchMemberLocation({
    required String familyId,
    required String userId,
  }) async {
    try {
      final response = await _client.get<dynamic>(
        ApiEndpoints.familyMemberLocation(familyId, userId),
        options: _json,
      );
      return _location(_data(response.data));
    } on ServerException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  @override
  Future<LocationTrackingStatus> fetchMemberTrackingStatus({
    required String familyId,
    required String userId,
  }) async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.familyMemberTrackingStatus(familyId, userId),
      options: _json,
    );
    return _parse(() => LocationTrackingStatus.fromData(_data(response.data)));
  }

  /// A location object, or null when there is none yet (`data: null`, or
  /// `data: {location: null}`).
  static MemberLocation? _location(Object? data) {
    if (data is Map &&
        data.containsKey('location') &&
        data['location'] == null) {
      return null;
    }
    final location = MemberLocation.tryParse(data);
    return location != null && location.hasCoordinates ? location : null;
  }

  /// The `data` of the `{success, message, data}` envelope. A non-JSON
  /// body or `success: false` is an error.
  static Object? _data(Object? body) {
    if (body is! Map) {
      throw const ServerException(
        'The server returned an unexpected response.',
      );
    }
    if (body['success'] == false) {
      final message = readText(body['message']);
      throw ServerException(
        message ?? 'The server could not complete the request.',
      );
    }
    return unwrapData(body);
  }

  static T _parse<T>(T Function() parse) {
    try {
      return parse();
    } on FormatException {
      throw const ServerException(
        'The server returned an unexpected response.',
      );
    }
  }
}
