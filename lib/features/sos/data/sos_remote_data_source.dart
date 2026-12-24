import 'package:dio/dio.dart';

import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../domain/active_sos_alert.dart';
import '../domain/sos_alert.dart';

/// The SOS endpoints: the four of FCM-apis.txt APIs 10, 14-16 (Postman
/// collection "04 - SOS") and the list of active alerts ([listActive]).
///
/// PROPOSED contract. Used in every production build, and in development
/// with `EYYE24_SOS_API` (`sosRemoteDataSourceProvider`), by `SosLiveScreen`
/// and `SosAlertScreen`. [trigger] alerts every other active member
/// of the family, so it must never be called from a test against the real
/// backend.
///
/// Throws the usual `AppException`s (`403` not an active member / may not
/// resolve, `404` unknown alert, `409` acknowledging an alert that is no
/// longer active, `422` invalid fields). The POSTs are never retried
/// automatically; [fetchDetails] and [listActive] get only the shared
/// client's single GET retry after a connection-level failure.
abstract class SosRemoteDataSource {
  /// `GET /sos/active`: the active alerts of all the user's Safe Circles,
  /// in the server's order (newest first). Empty when there are none.
  ///
  /// An entry without a valid SOS or circle id fails the whole call: it is
  /// never skipped, which could hide a real emergency.
  Future<List<ActiveSosAlert>> listActive();

  /// `POST /families/{familyId}/sos`. [latitude] and [longitude] are sent
  /// together or not at all.
  Future<SosAlert> trigger({
    required String familyId,
    String? message,
    double? latitude,
    double? longitude,
  });

  /// `GET /families/{familyId}/sos/{sosId}`.
  Future<SosAlert> fetchDetails({
    required String familyId,
    required String sosId,
  });

  /// `POST /families/{familyId}/sos/{sosId}/acknowledge` with `{}`.
  Future<SosAcknowledgement> acknowledge({
    required String familyId,
    required String sosId,
  });

  /// `POST /families/{familyId}/sos/{sosId}/resolve`. Returns the status the
  /// server reports afterwards (always [SosStatus.resolved] on success).
  Future<SosStatus> resolve({
    required String familyId,
    required String sosId,
    String? resolutionNote,
  });
}

class SosRemoteDataSourceImpl implements SosRemoteDataSource {
  SosRemoteDataSourceImpl(this._client);

  /// The shared authenticated client — its `AuthInterceptor` attaches the
  /// bearer token, so nothing here touches it.
  final ApiClient _client;

  static final _json = Options(headers: {'Accept': 'application/json'});

  /// Backend validation limits (`SosController`).
  static const int maxMessageLength = 500;
  static const int maxResolutionNoteLength = 2000;

  @override
  Future<List<ActiveSosAlert>> listActive() async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.activeSos,
      options: _json,
    );
    final data = _payload(response.data);
    if (data is! List) throw _unexpected();
    try {
      return [
        for (final item in data)
          if (item is Map)
            ActiveSosAlert.fromJson(item.cast<String, dynamic>())
          else
            throw const FormatException('sos.active'),
      ];
    } on FormatException {
      throw _unexpected();
    }
  }

  @override
  Future<SosAlert> trigger({
    required String familyId,
    String? message,
    double? latitude,
    double? longitude,
  }) async {
    if ((latitude == null) != (longitude == null)) {
      throw ArgumentError('latitude and longitude must be sent together');
    }
    if (latitude != null && (!latitude.isFinite || latitude.abs() > 90)) {
      throw ArgumentError.value(latitude, 'latitude');
    }
    if (longitude != null && (!longitude.isFinite || longitude.abs() > 180)) {
      throw ArgumentError.value(longitude, 'longitude');
    }
    final text = message?.trim();
    if (text != null && text.length > maxMessageLength) {
      throw ArgumentError.value(message, 'message', 'too long');
    }

    final response = await _client.post<dynamic>(
      ApiEndpoints.familySos(familyId),
      data: {
        if (text != null && text.isNotEmpty) 'message': text,
        'latitude': ?latitude,
        'longitude': ?longitude,
      },
      options: _json,
    );
    final alert = _parse(response.data, SosAlert.fromJson);
    // A response for another family, or an alert that is not active, is
    // not a confirmation that this SOS was raised.
    if (alert.familyId != familyId || alert.status != SosStatus.active) {
      throw _unexpected();
    }
    return alert;
  }

  @override
  Future<SosAlert> fetchDetails({
    required String familyId,
    required String sosId,
  }) async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.familySosAlert(familyId, sosId),
      options: _json,
    );
    final alert = _parse(response.data, SosAlert.fromJson);
    if (alert.familyId != familyId || alert.sosId != sosId) {
      throw _unexpected();
    }
    return alert;
  }

  @override
  Future<SosAcknowledgement> acknowledge({
    required String familyId,
    required String sosId,
  }) async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.familySosAcknowledge(familyId, sosId),
      data: const <String, dynamic>{},
      options: _json,
    );
    final ack = _parse(response.data, SosAcknowledgement.fromJson);
    if (ack.sosId != sosId) throw _unexpected();
    return ack;
  }

  @override
  Future<SosStatus> resolve({
    required String familyId,
    required String sosId,
    String? resolutionNote,
  }) async {
    final note = resolutionNote?.trim();
    if (note != null && note.length > maxResolutionNoteLength) {
      throw ArgumentError.value(resolutionNote, 'resolutionNote', 'too long');
    }
    final response = await _client.post<dynamic>(
      ApiEndpoints.familySosResolve(familyId, sosId),
      data: {if (note != null && note.isNotEmpty) 'resolution_note': note},
      options: _json,
    );
    final data = _data(response.data);
    final SosStatus? status;
    try {
      if (parseSosId(data['sos_id'], 'sos_id') != sosId) throw _unexpected();
      status = SosStatus.fromWire(data['status']);
    } on FormatException {
      throw _unexpected();
    }
    if (status != SosStatus.resolved) throw _unexpected();
    return SosStatus.resolved;
  }

  T _parse<T>(Object? body, T Function(Map<String, dynamic>) fromJson) {
    try {
      return fromJson(_data(body));
    } on FormatException {
      throw _unexpected();
    }
  }

  Map<String, dynamic> _data(Object? body) {
    final data = _payload(body);
    if (data is! Map) throw _unexpected();
    return data.cast<String, dynamic>();
  }

  /// The `data` of the `{success, message, data}` envelope. A non-JSON
  /// body or `success: false` is an error.
  Object? _payload(Object? body) {
    if (body is! Map) throw _unexpected();
    if (body['success'] == false) {
      final message = body['message'];
      throw ServerException(
        message is String && message.trim().isNotEmpty
            ? message
            : 'The server could not complete the request.',
      );
    }
    return body['data'];
  }

  static ServerException _unexpected() =>
      const ServerException('The server returned an unexpected response.');
}
