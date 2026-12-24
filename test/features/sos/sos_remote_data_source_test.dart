import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/network/interceptors/auth_interceptor.dart';
import 'package:eyye24_app/features/sos/data/sos_remote_data_source.dart';
import 'package:eyye24_app/features/sos/domain/sos_alert.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';

import '../auth/test_doubles.dart';

// Fake HTTP only. Nothing in this file reaches a real server: every request
// is answered by [_RecordingAdapter].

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

/// The illustrative 201 of FCM-apis.txt API 10 (family 12, alert 501).
Map<String, Object?> _created([Map<String, Object?> overrides = const {}]) => {
  'success': true,
  'message': 'SOS alert created.',
  'data': {
    'sos_id': 501,
    'family_id': 12,
    'triggered_by': 10,
    'status': 'active',
    'triggered_at': '2026-10-18T10:20:00Z',
    ...overrides,
  },
};

/// API 14's 200, plus the `triggered_at` / `resolved_at` the backend source
/// also returns.
Map<String, Object?> _details([Map<String, Object?> overrides = const {}]) => {
  'success': true,
  'data': {
    'sos_id': 501,
    'family_id': 12,
    'triggered_by': 10,
    'status': 'active',
    'message': 'Need help immediately',
    'latitude': 28.4595,
    'longitude': 77.0266,
    'triggered_at': '2026-10-18T10:20:00.000000Z',
    'resolved_at': null,
    ...overrides,
  },
};

Map<String, Object?> _acknowledged([Map<String, Object?> overrides = const {}]) => {
  'success': true,
  'message': 'SOS acknowledged.',
  'data': {'sos_id': 501, 'user_id': 11, 'acknowledged': true, ...overrides},
};

Map<String, Object?> _resolved([Map<String, Object?> overrides = const {}]) => {
  'success': true,
  'message': 'SOS resolved.',
  'data': {'sos_id': 501, 'status': 'resolved', ...overrides},
};

({SosRemoteDataSourceImpl source, _RecordingAdapter adapter}) _setUp(
  ResponseBody Function(RequestOptions) respond,
) {
  final local = FakeAuthLocalStorage()
    ..token = 'test-token'
    ..tokenType = 'Bearer';
  final adapter = _RecordingAdapter(respond);
  final dio = Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl))
    ..httpClientAdapter = adapter
    ..interceptors.add(AuthInterceptor(local));
  return (source: SosRemoteDataSourceImpl(ApiClient(dio: dio)), adapter: adapter);
}

Future<Object?> _errorOf(Future<Object?> Function() call) async {
  try {
    await call();
    return null;
  } catch (e) {
    return e;
  }
}

/// One call per endpoint, for the checks every endpoint shares.
final _calls = <String, Future<Object?> Function(SosRemoteDataSource)>{
  'trigger': (s) => s.trigger(familyId: '12'),
  'list active': (s) => s.listActive(),
  'details': (s) => s.fetchDetails(familyId: '12', sosId: '501'),
  'acknowledge': (s) => s.acknowledge(familyId: '12', sosId: '501'),
  'resolve': (s) => s.resolve(familyId: '12', sosId: '501'),
};

void main() {
  test('status wire values are exactly the documented ones', () {
    expect(SosStatus.active.wireValue, 'active');
    expect(SosStatus.resolved.wireValue, 'resolved');
    expect(SosStatus.fromWire('resolved'), SosStatus.resolved);
    expect(SosStatus.fromWire('ACTIVE'), isNull);
    expect(SosStatus.fromWire(null), isNull);
  });

  group('POST /families/{id}/sos (fake HTTP)', () {
    test('sends the documented body with the Bearer token and parses the '
        'documented 201', () async {
      final s = _setUp((_) => _json(201, _created()));

      final alert = await s.source.trigger(
        familyId: '12',
        message: '  Need help immediately ',
        latitude: 28.4595,
        longitude: 77.0266,
      );

      final request = s.adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.toString(), 'https://eyye24.com/api/v1/families/12/sos');
      expect(request.headers['Authorization'], 'Bearer test-token');
      expect(request.headers['Accept'], 'application/json');
      expect(jsonDecode(s.adapter.bodies.single), {
        'message': 'Need help immediately',
        'latitude': 28.4595,
        'longitude': 77.0266,
      });

      expect(alert.sosId, '501');
      expect(alert.familyId, '12');
      expect(alert.triggeredBy, '10');
      expect(alert.status, SosStatus.active);
      expect(alert.triggeredAt, DateTime.utc(2026, 10, 18, 10, 20));
      expect(alert.hasLocation, isFalse);
      expect(alert.message, isNull);
    });

    test('without a message or location the body is {}', () async {
      final s = _setUp((_) => _json(201, _created()));
      await s.source.trigger(familyId: '12', message: '   ');
      expect(jsonDecode(s.adapter.bodies.single), <String, Object?>{});
    });

    test('invalid input is refused before any request', () async {
      final s = _setUp((_) => _json(201, _created()));
      for (final call in <Future<Object?> Function()>[
        () => s.source.trigger(familyId: '12', latitude: 10),
        () => s.source.trigger(familyId: '12', longitude: 10),
        () => s.source.trigger(familyId: '12', latitude: 91, longitude: 0),
        () => s.source.trigger(familyId: '12', latitude: 0, longitude: -181),
        () => s.source.trigger(familyId: '12', latitude: double.nan, longitude: 0),
        () => s.source.trigger(familyId: '12', message: 'x' * 501),
      ]) {
        expect(await _errorOf(call), isA<ArgumentError>());
      }
      expect(s.adapter.requests, isEmpty);
    });

    test('a response for another family or a non-active alert is '
        'rejected', () async {
      for (final body in [
        _created({'family_id': 13}),
        _created({'status': 'resolved'}),
      ]) {
        final s = _setUp((_) => _json(201, body));
        expect(
          await _errorOf(() => s.source.trigger(familyId: '12')),
          isA<ServerException>(),
          reason: '$body',
        );
      }
    });

    test('missing or malformed required fields are rejected, never filled '
        'in', () async {
      for (final overrides in <Map<String, Object?>>[
        {'sos_id': null},
        {'sos_id': 0},
        {'sos_id': ''},
        {'family_id': null},
        {'triggered_by': null},
        {'status': null},
        {'status': 'cancelled'},
        {'triggered_at': 'just now'},
      ]) {
        final s = _setUp((_) => _json(201, _created(overrides)));
        expect(
          await _errorOf(() => s.source.trigger(familyId: '12')),
          isA<ServerException>(),
          reason: '$overrides',
        );
      }
    });
  });

  group('GET /families/{id}/sos/{sos} (fake HTTP)', () {
    test('uses GET with no body and parses every documented field', () async {
      final s = _setUp((_) => _json(200, _details()));

      final alert = await s.source.fetchDetails(familyId: '12', sosId: '501');

      final request = s.adapter.requests.single;
      expect(request.method, 'GET');
      expect(
        request.uri.toString(),
        'https://eyye24.com/api/v1/families/12/sos/501',
      );
      expect(request.headers['Authorization'], 'Bearer test-token');
      expect(s.adapter.bodies, isEmpty);
      expect(alert.status, SosStatus.active);
      expect(alert.message, 'Need help immediately');
      expect(alert.latitude, 28.4595);
      expect(alert.longitude, 77.0266);
      expect(alert.triggeredAt, DateTime.utc(2026, 10, 18, 10, 20));
      expect(alert.resolvedAt, isNull);
    });

    test('the documented 200 without timestamps, a null location and a '
        'resolved alert all parse', () async {
      final s = _setUp(
        (_) => _json(
          200,
          _details({
            'latitude': null,
            'longitude': null,
            'message': null,
            'status': 'resolved',
            'triggered_at': null,
            'resolved_at': '2026-10-18T10:40:00Z',
          }),
        ),
      );
      final alert = await s.source.fetchDetails(familyId: '12', sosId: '501');
      expect(alert.hasLocation, isFalse);
      expect(alert.message, isNull);
      expect(alert.status, SosStatus.resolved);
      expect(alert.triggeredAt, isNull);
      expect(alert.resolvedAt, DateTime.utc(2026, 10, 18, 10, 40));
    });

    test('decimal coordinates sent as strings and zone-less timestamps are '
        'read as numbers and UTC', () async {
      final s = _setUp(
        (_) => _json(
          200,
          _details({
            'latitude': '28.4595000',
            'longitude': '77.0266000',
            'triggered_at': '2026-10-18 10:20:00',
          }),
        ),
      );
      final alert = await s.source.fetchDetails(familyId: '12', sosId: '501');
      expect(alert.latitude, 28.4595);
      expect(alert.longitude, 77.0266);
      expect(alert.triggeredAt, DateTime.utc(2026, 10, 18, 10, 20));
      expect(alert.triggeredAt!.isUtc, isTrue);
    });

    test('ids are path-encoded', () async {
      final s = _setUp(
        (_) => _json(200, _details({'family_id': 'a/b', 'sos_id': 'c d'})),
      );
      await s.source.fetchDetails(familyId: 'a/b', sosId: 'c d');
      expect(
        s.adapter.requests.single.uri.path,
        '/api/v1/families/a%2Fb/sos/c%20d',
      );
    });

    test('another alert, another family or a bad location is rejected', () async {
      for (final overrides in <Map<String, Object?>>[
        {'sos_id': 502},
        {'family_id': 13},
        {'latitude': null},
        {'latitude': 95},
        {'longitude': 'east'},
        {'message': 42},
        {'resolved_at': 'later'},
      ]) {
        final s = _setUp((_) => _json(200, _details(overrides)));
        expect(
          await _errorOf(
            () => s.source.fetchDetails(familyId: '12', sosId: '501'),
          ),
          isA<ServerException>(),
          reason: '$overrides',
        );
      }
    });
  });

  group('POST /families/{id}/sos/{sos}/acknowledge (fake HTTP)', () {
    test('sends {} and returns the acknowledging user', () async {
      final s = _setUp((_) => _json(200, _acknowledged()));

      final ack = await s.source.acknowledge(familyId: '12', sosId: '501');

      final request = s.adapter.requests.single;
      expect(request.method, 'POST');
      expect(
        request.uri.toString(),
        'https://eyye24.com/api/v1/families/12/sos/501/acknowledge',
      );
      expect(jsonDecode(s.adapter.bodies.single), <String, Object?>{});
      expect(ack.sosId, '501');
      expect(ack.userId, '11');
    });

    test('acknowledged != true or another alert is rejected', () async {
      for (final overrides in <Map<String, Object?>>[
        {'acknowledged': false},
        {'acknowledged': null},
        {'acknowledged': 'true'},
        {'sos_id': 502},
        {'user_id': null},
      ]) {
        final s = _setUp((_) => _json(200, _acknowledged(overrides)));
        expect(
          await _errorOf(
            () => s.source.acknowledge(familyId: '12', sosId: '501'),
          ),
          isA<ServerException>(),
          reason: '$overrides',
        );
      }
    });

    test('409 (alert no longer active) is a ServerException with the '
        'backend message', () async {
      final s = _setUp(
        (_) => _json(409, {'message': 'SOS is no longer active.'}),
      );
      final error = await _errorOf(
        () => s.source.acknowledge(familyId: '12', sosId: '501'),
      );
      expect(error, isA<ServerException>());
      expect(error.toString(), contains('SOS is no longer active.'));
    });
  });

  group('POST /families/{id}/sos/{sos}/resolve (fake HTTP)', () {
    test('sends the trimmed note and returns resolved', () async {
      final s = _setUp((_) => _json(200, _resolved()));

      final status = await s.source.resolve(
        familyId: '12',
        sosId: '501',
        resolutionNote: ' Family member confirmed safe ',
      );

      final request = s.adapter.requests.single;
      expect(request.method, 'POST');
      expect(
        request.uri.toString(),
        'https://eyye24.com/api/v1/families/12/sos/501/resolve',
      );
      expect(jsonDecode(s.adapter.bodies.single), {
        'resolution_note': 'Family member confirmed safe',
      });
      expect(status, SosStatus.resolved);
    });

    test('without a note the body is {}', () async {
      final s = _setUp((_) => _json(200, _resolved()));
      await s.source.resolve(familyId: '12', sosId: '501', resolutionNote: ' ');
      expect(jsonDecode(s.adapter.bodies.single), <String, Object?>{});
    });

    test('a note over 2000 characters is refused before any request', () async {
      final s = _setUp((_) => _json(200, _resolved()));
      expect(
        await _errorOf(
          () => s.source.resolve(
            familyId: '12',
            sosId: '501',
            resolutionNote: 'x' * 2001,
          ),
        ),
        isA<ArgumentError>(),
      );
      expect(s.adapter.requests, isEmpty);
    });

    test('a status other than resolved, or another alert, is rejected', () async {
      for (final overrides in <Map<String, Object?>>[
        {'status': 'active'},
        {'status': null},
        {'sos_id': 502},
        {'sos_id': null},
      ]) {
        final s = _setUp((_) => _json(200, _resolved(overrides)));
        expect(
          await _errorOf(() => s.source.resolve(familyId: '12', sosId: '501')),
          isA<ServerException>(),
          reason: '$overrides',
        );
      }
    });
  });

  group('GET /sos/active (fake HTTP)', () {
    Map<String, Object?> item([Map<String, Object?> overrides = const {}]) => {
      'sos_id': 501,
      'family_id': 12,
      'family_name': 'Test Circle',
      'triggered_by': 10,
      'triggered_by_name': 'Test Sender',
      'raised_by_me': false,
      'message': 'Need help',
      'latitude': '28.4595000',
      'longitude': '77.0266000',
      'triggered_at': '2026-10-18T10:20:00.000000Z',
      'acknowledged_by_me': true,
      'ack_count': 2,
      ...overrides,
    };

    test('uses GET with the Bearer token and keeps the server order', () async {
      final s = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': [item(), item({'sos_id': 400, 'family_id': 13})],
        }),
      );
      final alerts = await s.source.listActive();

      final request = s.adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.uri.toString(), 'https://eyye24.com/api/v1/sos/active');
      expect(request.headers['Authorization'], 'Bearer test-token');
      expect(s.adapter.bodies, isEmpty);
      expect([for (final a in alerts) a.sosId], ['501', '400']);
      expect(alerts.first.latitude, 28.4595);
    });

    test('an empty array is an empty list', () async {
      final s = _setUp((_) => _json(200, {'success': true, 'data': <Object>[]}));
      expect(await s.source.listActive(), isEmpty);
    });

    test('one entry without a valid SOS or circle id fails the call, it is '
        'never skipped', () async {
      for (final bad in <Object?>[
        item({'sos_id': null}),
        item({'sos_id': 0}),
        item({'family_id': null}),
        item({'family_id': ' '}),
        'not an object',
        null,
      ]) {
        final s = _setUp(
          (_) => _json(200, {
            'success': true,
            'data': [item(), bad],
          }),
        );
        expect(
          await _errorOf(s.source.listActive),
          isA<ServerException>(),
          reason: '$bad',
        );
      }
    });
  });

  group('every SOS endpoint (fake HTTP)', () {
    test('a missing data block, success:false or a non-JSON body is an '
        'error', () async {
      for (final entry in _calls.entries) {
        for (final respond in <ResponseBody Function(RequestOptions)>[
          (_) => _json(200, {'success': true}),
          (_) => _json(200, {'success': true, 'data': 'ok'}),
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
          expect(
            await _errorOf(() => entry.value(s.source)),
            isA<ServerException>(),
            reason: entry.key,
          );
        }
      }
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
      for (final call in _calls.entries) {
        for (final entry in cases.entries) {
          final s = _setUp(
            (_) => _json(
              entry.key,
              {
                'message': 'Failed (${entry.key}).',
                'errors': {
                  'latitude': ['The latitude field must be between -90 and 90.'],
                },
              },
              headers: entry.key == 429 ? {'retry-after': ['30']} : null,
            ),
          );
          final error = await _errorOf(() => call.value(s.source));
          final reason = '${call.key} ${entry.key}';
          expect(error, entry.value, reason: reason);
          expect(s.adapter.requests, hasLength(1), reason: reason);
          if (error is UnauthorizedException) {
            expect(error.statusCode, entry.key, reason: reason);
          }
        }
      }
    });

    test('a connection failure: the POSTs are sent once, the GETs get the '
        'shared client\'s single connection retry', () async {
      for (final call in _calls.entries) {
        final isGet = call.key == 'details' || call.key == 'list active';
        final expected = isGet ? 2 : 1;
        final adapter = _RecordingAdapter(
          (options) => throw DioException.connectionError(
            requestOptions: options,
            reason: 'offline',
          ),
        );
        final dio = Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl))
          ..httpClientAdapter = adapter;
        final source = SosRemoteDataSourceImpl(ApiClient(dio: dio));
        expect(
          await _errorOf(() => call.value(source)),
          isA<NetworkException>(),
          reason: call.key,
        );
        expect(adapter.requests, hasLength(expected), reason: call.key);
      }
    });
  });

  group('build flag', () {
    test('EYYE24_SOS_API is off by default, so the provider is null', () {
      expect(AppConfig.sosApiEnabled, isFalse);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(sosApiEnabledProvider), isFalse);
      expect(container.read(sosRemoteDataSourceProvider), isNull);
    });

    test('switched on, the provider is the HTTP implementation', () {
      final container = ProviderContainer(
        overrides: [sosApiEnabledProvider.overrideWithValue(true)],
      );
      addTearDown(container.dispose);
      expect(
        container.read(sosRemoteDataSourceProvider),
        isA<SosRemoteDataSourceImpl>(),
      );
    });
  });
}
