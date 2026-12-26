import 'package:dio/dio.dart';

import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../location/domain/location_update.dart';
import '../domain/sos_alert.dart';
import '../domain/sos_live_location.dart';

/// The live location of an active SOS (backend
/// `LocationAdvancedController::sosTrail` / `sosStatus` / `sosLocation`).
///
/// Both reads answer members of that Safe Circle while the SOS is active.
/// Afterwards they answer `403` for everyone but the sender; a removed
/// member gets the same `403`, so the caller asks SOS Details which it is.
/// Throws the usual `AppException`s.
abstract class SosLocationRemoteDataSource {
  /// `GET /families/{familyId}/sos/{sosId}/tracking-status`.
  Future<SosTrackingStatus> fetchTrackingStatus({
    required String familyId,
    required String sosId,
  });

  /// `GET /families/{familyId}/sos/{sosId}/locations?page={page}`.
  Future<SosTrailPage> fetchTrailPage({
    required String familyId,
    required String sosId,
    int page = 1,
  });

  /// `POST /families/{familyId}/sos/{sosId}/locations`: one position of the
  /// member who raised the SOS, while it is active (afterwards `409`).
  ///
  /// [LocationUpdate.eventUuid] must be new for every alert: the server
  /// answers `200` to one it already has, for any alert, and stores nothing.
  Future<void> uploadPoint({
    required String familyId,
    required String sosId,
    required LocationUpdate update,
  });
}

class SosLocationRemoteDataSourceImpl implements SosLocationRemoteDataSource {
  SosLocationRemoteDataSourceImpl(this._client);

  final ApiClient _client;

  static final _json = Options(headers: {'Accept': 'application/json'});

  @override
  Future<SosTrackingStatus> fetchTrackingStatus({
    required String familyId,
    required String sosId,
  }) async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.familySosTrackingStatus(familyId, sosId),
      options: _json,
    );
    final data = _data(response.data);
    try {
      if (parseSosId(data['sos_id'], 'sos_id') != sosId) throw _unexpected();
      return SosTrackingStatus.fromJson(data);
    } on FormatException {
      throw _unexpected();
    }
  }

  @override
  Future<SosTrailPage> fetchTrailPage({
    required String familyId,
    required String sosId,
    int page = 1,
  }) async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.familySosLocations(familyId, sosId),
      queryParameters: {'page': page},
      options: _json,
    );
    // Laravel's paginator: {current_page, data: [...], last_page, ...}.
    final data = _data(response.data);
    final rows = data['data'];
    final lastPage = data['last_page'];
    if (rows is! List || lastPage is! int || lastPage < 1) throw _unexpected();
    try {
      return SosTrailPage(
        points: [
          for (final row in rows)
            if (row is Map)
              SosLocationPoint.fromJson(row.cast<String, dynamic>())
            else
              throw const FormatException('sos.location'),
        ],
        lastPage: lastPage,
      );
    } on FormatException {
      throw _unexpected();
    }
  }

  @override
  Future<void> uploadPoint({
    required String familyId,
    required String sosId,
    required LocationUpdate update,
  }) async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.familySosLocations(familyId, sosId),
      data: update.toJson(),
      options: _json,
    );
    _data(response.data);
  }

  /// The `data` of the `{success, data}` envelope.
  Map<String, dynamic> _data(Object? body) {
    if (body is! Map || body['success'] == false) throw _unexpected();
    final data = body['data'];
    if (data is! Map) throw _unexpected();
    return data.cast<String, dynamic>();
  }

  static ServerException _unexpected() =>
      const ServerException('The server returned an unexpected response.');
}
