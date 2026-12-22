import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/network/interceptors/auth_interceptor.dart';
import 'package:eyye24_app/features/safety_reminder/data/safety_reminder_local_store.dart';
import 'package:eyye24_app/features/safety_reminder/data/safety_reminder_remote_data_source.dart';
import 'package:eyye24_app/features/safety_reminder/domain/safety_reminder.dart';

import '../auth/test_doubles.dart';
import 'safety_reminder_test_doubles.dart';

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.respond);

  ResponseBody Function(RequestOptions options) respond;
  final List<RequestOptions> requests = [];
  final List<String> bodies = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (requestStream != null) {
      final bytes = await requestStream.expand((chunk) => chunk).toList();
      bodies.add(utf8.decode(bytes));
    }
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

/// The device clock is 5 seconds behind the documented `server_time`.
final _deviceNow = DateTime.utc(2026, 12, 21, 10, 0, 0);

({SafetyReminderRemoteDataSourceImpl source, _RecordingAdapter adapter}) _setUp(
  ResponseBody Function(RequestOptions) respond,
) {
  final local = FakeAuthLocalStorage()
    ..token = 'test-token'
    ..tokenType = 'Bearer';
  final adapter = _RecordingAdapter(respond);
  final dio = Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl))
    ..httpClientAdapter = adapter
    ..interceptors.add(AuthInterceptor(local));
  return (
    source: SafetyReminderRemoteDataSourceImpl(
      ApiClient(dio: dio),
      now: () => _deviceNow,
    ),
    adapter: adapter,
  );
}

Future<Object?> _errorOf(Future<Object?> Function() call) async {
  try {
    await call();
    return null;
  } catch (e) {
    return e;
  }
}

void main() {
  group('GET /safety-reminder', () {
    test('parses the documented body with the Bearer token', () async {
      final s = _setUp((_) => _json(200, envelope(reminderJson())));

      final reminder = await s.source.fetch();

      final request = s.adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.path, '/safety-reminder');
      expect(request.headers['Authorization'], 'Bearer test-token');
      expect(request.headers['Accept'], 'application/json');
      expect(reminder.enabled, isTrue);
      expect(reminder.interval, ReminderInterval.twelveHours);
      expect(reminder.status, SafetyReminderStatus.ok);
      expect(reminder.graceMinutes, 60);
      expect(reminder.nextCheckInAt, DateTime.utc(2026, 12, 21, 22).toLocal());
      expect(reminder.lastCheckInAt, DateTime.utc(2026, 12, 21, 10).toLocal());
      expect(reminder.missedAlertSentAt, isNull);
      // server_time 10:00:05 vs device 10:00:00.
      expect(reminder.clockOffset, const Duration(seconds: 5));
      expect(reminder.isConfigured, isTrue);
    });

    test(
      'no saved reminder: off and not configured, nothing invented',
      () async {
        final s = _setUp(
          (_) => _json(
            200,
            envelope(
              reminderJson(
                enabled: false,
                status: 'off',
                nextDueAt: null,
                lastCheckInAt: null,
              ),
            ),
          ),
        );

        final reminder = await s.source.fetch();

        expect(reminder.enabled, isFalse);
        expect(reminder.status, SafetyReminderStatus.off);
        expect(reminder.nextCheckInAt, isNull);
        expect(reminder.lastCheckInAt, isNull);
        expect(reminder.isConfigured, isFalse);
      },
    );

    group('"configured"', () {
      Future<SafetyReminder> fetch(Map<String, Object?> data) =>
          _setUp((_) => _json(200, envelope(data))).source.fetch();

      test('false: never set up', () async {
        final reminder = await fetch(
          reminderJson(
            configured: false,
            enabled: false,
            status: 'off',
            nextDueAt: null,
            lastCheckInAt: null,
          ),
        );
        expect(reminder.configured, isFalse);
        expect(reminder.isConfigured, isFalse);
      });

      test('false wins over history the server still reports', () async {
        final reminder = await fetch(
          reminderJson(configured: false, enabled: false, status: 'off'),
        );
        expect(reminder.lastCheckInAt, isNotNull);
        expect(reminder.isConfigured, isFalse);
      });

      test('true + disabled without history: configured and off, with the '
          'saved interval', () async {
        final reminder = await fetch(
          reminderJson(
            configured: true,
            enabled: false,
            intervalHours: 6,
            status: 'off',
            nextDueAt: null,
            lastCheckInAt: null,
          ),
        );
        expect(reminder.configured, isTrue);
        expect(reminder.isConfigured, isTrue);
        expect(reminder.enabled, isFalse);
        expect(reminder.status, SafetyReminderStatus.off);
        expect(reminder.interval, ReminderInterval.sixHours);
      });

      test('true + enabled', () async {
        final reminder = await fetch(reminderJson(configured: true));
        expect(reminder.isConfigured, isTrue);
        expect(reminder.enabled, isTrue);
        expect(reminder.status, SafetyReminderStatus.ok);
      });

      test('missing (older backend): guessed from the other fields', () async {
        final on = await fetch(reminderJson());
        expect(on.configured, isNull);
        expect(on.isConfigured, isTrue);

        final offNoHistory = await fetch(
          reminderJson(
            enabled: false,
            status: 'off',
            nextDueAt: null,
            lastCheckInAt: null,
          ),
        );
        expect(offNoHistory.configured, isNull);
        expect(offNoHistory.isConfigured, isFalse);

        final offWithHistory = await fetch(
          reminderJson(enabled: false, status: 'off', nextDueAt: null),
        );
        expect(offWithHistory.isConfigured, isTrue);
      });

      test('not a bool is a ServerException', () async {
        final s = _setUp(
          (_) => _json(200, envelope({...reminderJson(), 'configured': 1})),
        );
        expect(await _errorOf(s.source.fetch), isA<ServerException>());
      });
    });

    final malformed = <String, Map<String, Object?>>{
      'unknown interval': reminderJson(intervalHours: 8),
      'unknown status': reminderJson(status: 'late'),
      'enabled not a bool': {...reminderJson(), 'enabled': 'true'},
      'missing server_time': {...reminderJson()}..remove('server_time'),
      'bad date': reminderJson(nextDueAt: 'tomorrow'),
    };
    malformed.forEach((name, data) {
      test('malformed data ($name) is a ServerException', () async {
        final s = _setUp((_) => _json(200, envelope(data)));
        expect(await _errorOf(s.source.fetch), isA<ServerException>());
      });
    });

    test('success:false and a missing data object are errors', () async {
      var s = _setUp((_) => _json(200, {'success': false, 'message': 'Nope.'}));
      final error = await _errorOf(s.source.fetch);
      expect(error, isA<ServerException>());
      expect((error as ServerException).message, 'Nope.');

      s = _setUp((_) => _json(200, {'success': true}));
      expect(await _errorOf(s.source.fetch), isA<ServerException>());
    });

    test('404 (backend not deployed) keeps its status code', () async {
      final s = _setUp((_) => _json(404, {'message': 'Not Found'}));
      final error = await _errorOf(s.source.fetch);
      expect(error, isA<ServerException>());
      expect((error as ServerException).statusCode, 404);
    });

    test('401 is an UnauthorizedException', () async {
      final s = _setUp((_) => _json(401, {'message': 'Unauthenticated.'}));
      final error = await _errorOf(s.source.fetch);
      expect(error, isA<UnauthorizedException>());
      expect((error as UnauthorizedException).statusCode, 401);
    });
  });

  group('PUT /safety-reminder', () {
    test('sends exactly {enabled, interval_hours}', () async {
      final s = _setUp(
        (_) => _json(
          200,
          envelope(reminderJson(intervalHours: 6), message: 'Updated.'),
        ),
      );

      final reminder = await s.source.update(
        enabled: true,
        interval: ReminderInterval.sixHours,
      );

      final request = s.adapter.requests.single;
      expect(request.method, 'PUT');
      expect(request.path, '/safety-reminder');
      expect(jsonDecode(s.adapter.bodies.single), {
        'enabled': true,
        'interval_hours': 6,
      });
      expect(reminder.interval, ReminderInterval.sixHours);
    });

    test('a response with other settings is not a confirmation', () async {
      final s = _setUp((_) => _json(200, envelope(reminderJson())));
      expect(
        await _errorOf(
          () => s.source.update(
            enabled: true,
            interval: ReminderInterval.sixHours,
          ),
        ),
        isA<ServerException>(),
      );
    });

    test('turning off answers configured true (not "never set up")', () async {
      final s = _setUp(
        (_) => _json(
          200,
          envelope(
            reminderJson(
              configured: true,
              enabled: false,
              status: 'off',
              nextDueAt: null,
              lastCheckInAt: null,
            ),
          ),
        ),
      );
      final reminder = await s.source.update(
        enabled: false,
        interval: ReminderInterval.twelveHours,
      );
      expect(reminder.enabled, isFalse);
      expect(reminder.isConfigured, isTrue);
    });

    test('configured false is not a confirmation of a save', () async {
      final s = _setUp(
        (_) => _json(200, envelope(reminderJson(configured: false))),
      );
      expect(
        await _errorOf(
          () => s.source.update(
            enabled: true,
            interval: ReminderInterval.twelveHours,
          ),
        ),
        isA<ServerException>(),
      );
    });

    test('422 keeps the field errors', () async {
      final s = _setUp(
        (_) => _json(422, {
          'message': 'The selected interval hours is invalid.',
          'errors': {
            'interval_hours': ['The selected interval hours is invalid.'],
          },
        }),
      );
      final error = await _errorOf(
        () =>
            s.source.update(enabled: true, interval: ReminderInterval.sixHours),
      );
      expect(error, isA<ValidationException>());
      expect(
        (error as ValidationException).fieldErrors.keys,
        contains('interval_hours'),
      );
    });
  });

  group('POST /safety-reminder/check-in', () {
    test('201: sends only the uuid and parses the check-in', () async {
      final s = _setUp((_) => _json(201, checkInEnvelope()));

      final result = await s.source.checkIn(checkInUuid: testUuid);

      final request = s.adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/safety-reminder/check-in');
      expect(jsonDecode(s.adapter.bodies.single), {'check_in_uuid': testUuid});
      expect(result.replayed, isFalse);
      expect(result.checkInId, '901');
      expect(result.checkedInAt, DateTime.utc(2026, 12, 21, 10).toLocal());
      expect(result.reminder.enabled, isTrue);
    });

    test('reads "configured" from the check-in response', () async {
      final s = _setUp(
        (_) => _json(
          201,
          checkInEnvelope(reminder: reminderJson(configured: true)),
        ),
      );
      final result = await s.source.checkIn(checkInUuid: testUuid);
      expect(result.reminder.configured, isTrue);
    });

    test('200 replay: replayed is true', () async {
      final s = _setUp((_) => _json(200, checkInEnvelope(replayed: true)));
      final result = await s.source.checkIn(checkInUuid: testUuid);
      expect(result.replayed, isTrue);
    });

    test('a confirmation for another uuid is rejected', () async {
      final s = _setUp(
        (_) => _json(
          201,
          checkInEnvelope(uuid: '00000000-0000-4000-8000-000000000000'),
        ),
      );
      expect(
        await _errorOf(() => s.source.checkIn(checkInUuid: testUuid)),
        isA<ServerException>(),
      );
    });

    test('missing replayed / check_in is rejected', () async {
      final body = checkInEnvelope();
      (body['data'] as Map).remove('replayed');
      final s = _setUp((_) => _json(201, body));
      expect(
        await _errorOf(() => s.source.checkIn(checkInUuid: testUuid)),
        isA<ServerException>(),
      );
    });

    test('409 (reminder off) keeps its status code', () async {
      final s = _setUp(
        (_) => _json(409, {'message': 'Safety reminder is off.'}),
      );
      final error = await _errorOf(
        () => s.source.checkIn(checkInUuid: testUuid),
      );
      expect(error, isA<ServerException>());
      expect((error as ServerException).statusCode, 409);
      expect(error.message, 'Safety reminder is off.');
    });
  });

  group('uuid', () {
    test('generateUuidV4 produces distinct v4 uuids', () {
      final rng = Random(1);
      final a = generateUuidV4(rng);
      final b = generateUuidV4(rng);
      expect(isUuidV4(a), isTrue, reason: a);
      expect(isUuidV4(b), isTrue, reason: b);
      expect(a, isNot(b));
      expect(isUuidV4(generateUuidV4()), isTrue);
      expect(isUuidV4('not-a-uuid'), isFalse);
    });
  });
}
