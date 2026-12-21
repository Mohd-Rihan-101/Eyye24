import 'package:dio/dio.dart';

import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../domain/safety_reminder.dart';

/// The signed-in user's Safety Reminder (eyye24-Backend
/// `Api Docs/SAFETY-REMINDER-APIs.txt`):
///  * `GET /safety-reminder`
///  * `PUT /safety-reminder` `{enabled, interval_hours}`
///  * `POST /safety-reminder/check-in` `{check_in_uuid}`
///
/// The reminder belongs to the user behind the token; no user or family id
/// is ever sent. Responses are parsed strictly ([SafetyReminder.fromJson]):
/// a missing or malformed field is a [ServerException], never a made-up
/// value. HTTP errors arrive as the usual `AppException`s (`404` while the
/// backend is not deployed, `409` for a check-in while the reminder is off,
/// `422`, `401`, `429`).
abstract class SafetyReminderRemoteDataSource {
  Future<SafetyReminder> fetch();

  Future<SafetyReminder> update({
    required bool enabled,
    required ReminderInterval interval,
  });

  /// Idempotent per [checkInUuid]: the server answers a repeat with `200`
  /// and `replayed: true` and changes nothing.
  Future<SafetyCheckInResult> checkIn({required String checkInUuid});
}

/// A confirmed `POST /safety-reminder/check-in`.
class SafetyCheckInResult {
  const SafetyCheckInResult({
    required this.reminder,
    required this.checkInId,
    required this.checkInUuid,
    required this.checkedInAt,
    required this.replayed,
  });

  /// The reminder state after the check-in (the current state on a replay).
  final SafetyReminder reminder;
  final String checkInId;
  final String checkInUuid;
  final DateTime checkedInAt;

  /// True when the server had already recorded this [checkInUuid].
  final bool replayed;
}

class SafetyReminderRemoteDataSourceImpl
    implements SafetyReminderRemoteDataSource {
  SafetyReminderRemoteDataSourceImpl(this._client, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  /// The shared authenticated client (its `AuthInterceptor` adds the token).
  final ApiClient _client;

  /// The device clock, read when a response arrives, to work out how far it
  /// is from the server's `server_time`.
  final DateTime Function() _now;

  static final _json = Options(
    headers: {'Accept': 'application/json'},
    contentType: Headers.jsonContentType,
  );

  @override
  Future<SafetyReminder> fetch() async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.safetyReminder,
      options: _json,
    );
    return _reminder(_data(response.data));
  }

  @override
  Future<SafetyReminder> update({
    required bool enabled,
    required ReminderInterval interval,
  }) async {
    final response = await _client.put<dynamic>(
      ApiEndpoints.safetyReminder,
      data: {'enabled': enabled, 'interval_hours': interval.hours},
      options: _json,
    );
    final reminder = _reminder(_data(response.data));
    // The server applies exactly what was sent; anything else is not a
    // confirmation of this save. A save always leaves a saved reminder, so
    // `configured` is true here (or absent on an older backend).
    if (reminder.enabled != enabled ||
        reminder.interval != interval ||
        reminder.configured == false) {
      throw _unexpected();
    }
    return reminder;
  }

  @override
  Future<SafetyCheckInResult> checkIn({required String checkInUuid}) async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.safetyReminderCheckIn,
      data: {'check_in_uuid': checkInUuid},
      options: _json,
    );
    final data = _data(response.data);
    final reminder = _reminder(data);
    final checkIn = data['check_in'];
    final replayed = data['replayed'];
    if (checkIn is! Map || replayed is! bool) throw _unexpected();
    final id = checkIn['check_in_id'];
    final uuid = checkIn['check_in_uuid'];
    final at = checkIn['checked_in_at'];
    final checkedInAt = at is String ? DateTime.tryParse(at) : null;
    if ((id is! int && id is! String) ||
        '$id'.isEmpty ||
        checkedInAt == null ||
        // A confirmation for another press is not a confirmation of this one.
        (uuid is String && uuid.toLowerCase() != checkInUuid.toLowerCase())) {
      throw _unexpected();
    }
    return SafetyCheckInResult(
      reminder: reminder,
      checkInId: '$id',
      checkInUuid: checkInUuid,
      checkedInAt: checkedInAt.toLocal(),
      replayed: replayed,
    );
  }

  SafetyReminder _reminder(Map<String, dynamic> data) {
    try {
      return SafetyReminder.fromJson(data, receivedAt: _now());
    } on FormatException {
      throw _unexpected();
    }
  }

  /// The `{success, message, data}` envelope's `data` object. A non-JSON
  /// body, `success: false` or a missing `data` is an error.
  static Map<String, dynamic> _data(Object? body) {
    if (body is! Map) throw _unexpected();
    if (body['success'] != true) {
      final message = body['message'];
      throw ServerException(
        message is String && message.trim().isNotEmpty
            ? message
            : 'The server could not complete the request.',
      );
    }
    final data = body['data'];
    if (data is! Map) throw _unexpected();
    return data.cast<String, dynamic>();
  }

  static ServerException _unexpected() =>
      const ServerException('The server returned an unexpected response.');
}
