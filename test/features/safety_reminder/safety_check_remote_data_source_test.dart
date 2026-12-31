import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/network/interceptors/auth_interceptor.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/safety_reminder/data/safety_check_remote_data_source.dart';
import 'package:eyye24_app/features/safety_reminder/domain/safety_check.dart';
import 'package:eyye24_app/features/safety_reminder/domain/safety_reminder.dart';
import 'package:eyye24_app/features/safety_reminder/presentation/providers/safety_check_providers.dart';
import 'package:eyye24_app/features/safety_reminder/presentation/providers/safety_reminder_controller.dart';
import 'package:eyye24_app/features/safety_reminder/presentation/screens/safety_reminder_screen.dart';

import '../../support/demo_test_doubles.dart';
import '../auth/test_doubles.dart';
import '../family/family_test_doubles.dart';
import 'safety_reminder_test_doubles.dart';

/// Records every outgoing request (and its body) and answers with [respond].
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

ResponseBody _json(int status, Object body, {Map<String, List<String>>? headers}) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        ...?headers,
      },
    );

/// The illustrative 201 from FCM-apis.txt API 12, for [status] in family 12.
Map<String, Object?> _created({
  String status = 'safe',
  Object? familyId = 12,
  Map<String, Object?> overrides = const {},
}) => {
  'success': true,
  'message': 'Safety check-in recorded.',
  'data': {
    'checkin_id': 701,
    'family_id': familyId,
    'user_id': 10,
    'status': status,
    'checked_in_at': '2026-10-18T10:30:00Z',
    ...overrides,
  },
};

({SafetyCheckRemoteDataSourceImpl source, _RecordingAdapter adapter}) _setUp(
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
    source: SafetyCheckRemoteDataSourceImpl(ApiClient(dio: dio)),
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
  test('status wire values are exactly the documented ones', () {
    expect(SafetyCheckStatus.safe.wireValue, 'safe');
    expect(SafetyCheckStatus.needHelp.wireValue, 'need_help');
    expect(SafetyCheckStatus.fromWire('need_help'), SafetyCheckStatus.needHelp);
    expect(SafetyCheckStatus.fromWire('SAFE'), isNull);
    expect(SafetyCheckStatus.fromWire(null), isNull);
  });

  group('POST /families/{id}/safety-check (fake HTTP)', () {
    test('sends only {"status"} with the Bearer token and parses the '
        'documented 201', () async {
      final s = _setUp((_) => _json(201, _created()));

      final checkIn = await s.source.submit(
        familyId: '12',
        status: SafetyCheckStatus.safe,
      );

      final request = s.adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.toString(), 'https://eyye24.com/api/v1/families/12/safety-check');
      expect(request.headers['Authorization'], 'Bearer test-token');
      expect(request.headers['Accept'], 'application/json');
      expect(jsonDecode(s.adapter.bodies.single), {'status': 'safe'});

      expect(checkIn.checkinId, '701');
      expect(checkIn.familyId, '12');
      expect(checkIn.userId, '10');
      expect(checkIn.status, SafetyCheckStatus.safe);
      expect(checkIn.checkedInAt, DateTime.utc(2026, 10, 18, 10, 30));
    });

    test('need_help is sent with its documented wire value', () async {
      final s = _setUp((_) => _json(201, _created(status: 'need_help')));
      final checkIn = await s.source.submit(
        familyId: '12',
        status: SafetyCheckStatus.needHelp,
      );
      expect(jsonDecode(s.adapter.bodies.single), {'status': 'need_help'});
      expect(checkIn.status, SafetyCheckStatus.needHelp);
    });

    test('the family id is path-encoded', () async {
      final s = _setUp((_) => _json(201, _created(familyId: 'a/b')));
      await s.source.submit(familyId: 'a/b', status: SafetyCheckStatus.safe);
      expect(
        s.adapter.requests.single.uri.path,
        '/api/v1/families/a%2Fb/safety-check',
      );
    });

    test('a 200 with the same body is accepted too', () async {
      final s = _setUp((_) => _json(200, _created()));
      final checkIn = await s.source.submit(
        familyId: '12',
        status: SafetyCheckStatus.safe,
      );
      expect(checkIn.checkinId, '701');
    });

    test('a response for another family or another status is rejected', () async {
      for (final body in [
        _created(familyId: 13),
        _created(status: 'need_help'),
      ]) {
        final s = _setUp((_) => _json(201, body));
        final error = await _errorOf(
          () => s.source.submit(familyId: '12', status: SafetyCheckStatus.safe),
        );
        expect(error, isA<ServerException>(), reason: '$body');
      }
    });

    test('missing or malformed required fields are rejected, never filled '
        'in', () async {
      for (final overrides in <Map<String, Object?>>[
        {'checkin_id': null},
        {'checkin_id': 0},
        {'checkin_id': ''},
        {'family_id': null},
        {'user_id': null},
        {'status': null},
        {'status': 'ok'},
        {'checked_in_at': null},
        {'checked_in_at': 'yesterday'},
      ]) {
        final s = _setUp((_) => _json(201, _created(overrides: overrides)));
        final error = await _errorOf(
          () => s.source.submit(familyId: '12', status: SafetyCheckStatus.safe),
        );
        expect(error, isA<ServerException>(), reason: '$overrides');
      }
    });

    test('a missing data block, success:false or a non-JSON body is an '
        'error', () async {
      for (final respond in <ResponseBody Function(RequestOptions)>[
        (_) => _json(201, {'success': true}),
        (_) => _json(201, {'success': true, 'data': 'recorded'}),
        (_) => _json(200, {'success': false, 'message': 'Not a member.'}),
        (_) => ResponseBody.fromString(
          '<!DOCTYPE html><html></html>',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html; charset=UTF-8'],
          },
        ),
      ]) {
        final s = _setUp(respond);
        final error = await _errorOf(
          () => s.source.submit(familyId: '12', status: SafetyCheckStatus.safe),
        );
        expect(error, isA<ServerException>());
      }
      final refused = _setUp(
        (_) => _json(200, {'success': false, 'message': 'Not a member.'}),
      );
      expect(
        (await _errorOf(
          () => refused.source.submit(familyId: '12', status: SafetyCheckStatus.safe),
        )).toString(),
        'Not a member.',
      );
    });

    test('auth, validation and server errors map to the usual exceptions and '
        'are sent exactly once (no automatic retry)', () async {
      final cases = <int, Matcher>{
        401: isA<UnauthorizedException>(),
        403: isA<UnauthorizedException>(),
        404: isA<ServerException>(),
        409: isA<ServerException>(),
        422: isA<ValidationException>(),
        429: isA<ServerException>(),
        500: isA<ServerException>(),
        503: isA<ServerException>(),
      };
      for (final entry in cases.entries) {
        final s = _setUp(
          (_) => _json(
            entry.key,
            {
              'message': 'Failed (${entry.key}).',
              'errors': {
                'status': ['The selected status is invalid.'],
              },
            },
            headers: entry.key == 429 ? {'retry-after': ['30']} : null,
          ),
        );
        final error = await _errorOf(
          () => s.source.submit(familyId: '12', status: SafetyCheckStatus.safe),
        );
        expect(error, entry.value, reason: '${entry.key}');
        expect(s.adapter.requests, hasLength(1), reason: '${entry.key}');
        if (error is UnauthorizedException) expect(error.statusCode, entry.key);
        if (error is ValidationException) {
          expect(error.fieldErrors['status'], ['The selected status is invalid.']);
        }
        if (entry.key == 429) {
          expect((error as ServerException).retryAfterSeconds, 30);
        }
      }
    });

    test('a connection failure is not retried either', () async {
      final adapter = _RecordingAdapter(
        (options) => throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        ),
      );
      final dio = Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl))
        ..httpClientAdapter = adapter;
      final source = SafetyCheckRemoteDataSourceImpl(ApiClient(dio: dio));

      final error = await _errorOf(
        () => source.submit(familyId: '12', status: SafetyCheckStatus.safe),
      );
      expect(error, isA<NetworkException>());
      expect(adapter.requests, hasLength(1));
    });
  });

  group('build flag', () {
    test('EYYE24_SAFETY_CHECK_API is off by default, so the provider is '
        'null', () {
      expect(AppConfig.safetyCheckApiEnabled, isFalse);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(safetyCheckApiEnabledProvider), isFalse);
      expect(container.read(safetyCheckRemoteDataSourceProvider), isNull);
    });

    test('switched on, the provider is the HTTP implementation', () {
      final container = ProviderContainer(
        overrides: [safetyCheckApiEnabledProvider.overrideWithValue(true)],
      );
      addTearDown(container.dispose);
      expect(
        container.read(safetyCheckRemoteDataSourceProvider),
        isA<SafetyCheckRemoteDataSourceImpl>(),
      );
    });
  });

  // The Safety Reminder screen uses its own endpoints
  // (`/safety-reminder/check-in`), never this per-circle client. This
  // proves it for the check-in action, with the flag off and on: the
  // reminder calls go to the reminder data source and nothing else touches
  // the shared client.
  for (final flagOn in [false, true]) {
    testWidgets('UI: "I\'m Safe — Check In" uses the Safety Reminder API, '
        'never POST /families/{id}/safety-check (flag '
        '${flagOn ? 'on' : 'off'})', (tester) async {
      final recorder = RecordingInterceptor();
      final reminderRemote = FakeSafetyReminderRemote(
        reminder: serverReminder(interval: ReminderInterval.twelveHours),
      );
      final container = ProviderContainer(
        overrides: [
          ...familyTestOverrides(FakeFamilyRemoteDataSource()),
          localStoreProvider.overrideWithValue(FakeLocalStore()),
          ...safetyReminderOverrides(reminderRemote),
          recordApiCalls(recorder),
          safetyCheckApiEnabledProvider.overrideWithValue(flagOn),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const SafetyReminderScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.text("I'm Safe — Check In");
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(reminderRemote.checkInUuids, hasLength(1));
      expect(
        container.read(safetyReminderProvider).requireValue.reminder!
            .lastCheckInAt,
        isNotNull,
      );
      expect(recorder.requests, isEmpty);
    });
  }
}
