// Fake-HTTP tests for the Phase 1 location endpoints. No request leaves
// the process: a recording adapter answers every call.

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/network/interceptors/auth_interceptor.dart';
import 'package:eyye24_app/features/location/data/location_remote_data_source.dart';
import 'package:eyye24_app/features/location/domain/location_update.dart';

import '../auth/test_doubles.dart';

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
    } else {
      bodies.add('');
    }
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object? body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

const _base = 'https://eyye24.com/api/v1';

({LocationRemoteDataSourceImpl source, _RecordingAdapter adapter}) _setUp(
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
    source: LocationRemoteDataSourceImpl(ApiClient(dio: dio)),
    adapter: adapter,
  );
}

void _expectRequest(
  _RecordingAdapter adapter,
  String method,
  String path, {
  Map<String, Object?>? body,
}) {
  final req = adapter.requests.last;
  expect(req.method, method);
  expect(req.uri.toString(), '$_base$path');
  expect(req.headers['Authorization'], 'Bearer test-token');
  expect(req.headers['Accept'], 'application/json');
  if (body == null) {
    expect(adapter.bodies.last, isEmpty);
  } else {
    final sent = jsonDecode(adapter.bodies.last) as Map<String, Object?>;
    expect(sent, body);
    expect(sent.containsKey('user_id'), isFalse);
  }
}

Map<String, Object?> _ok(Object? data) => {
  'success': true,
  'message': 'OK',
  'data': data,
};

void main() {
  test('GET /locations/me/status', () async {
    final s = _setUp(
      (_) => _json(
        200,
        _ok({
          'tracking_enabled': true,
          'sharing_enabled': false,
          'history_enabled': true,
          'last_recorded_at': null,
          'is_stale': true,
        }),
      ),
    );
    final status = await s.source.fetchMyStatus();
    _expectRequest(s.adapter, 'GET', '/locations/me/status');
    expect(status.trackingEnabled, isTrue);
    expect(status.sharingEnabled, isFalse);
    expect(status.isStale, isTrue);
  });

  test('PATCH /locations/me/status sends all three flags', () async {
    final s = _setUp((_) => _json(200, _ok({'tracking_enabled': true})));
    final updated = await s.source.updateMyStatus(
      trackingEnabled: true,
      sharingEnabled: false,
      historyEnabled: true,
    );
    _expectRequest(
      s.adapter,
      'PATCH',
      '/locations/me/status',
      body: {
        'tracking_enabled': true,
        'sharing_enabled': false,
        'history_enabled': true,
      },
    );
    expect(updated!.trackingEnabled, isTrue);
  });

  test('PATCH status without a status body returns null (caller '
      're-fetches)', () async {
    final s = _setUp((_) => _json(200, {'success': true, 'message': 'Saved'}));
    expect(
      await s.source.updateMyStatus(
        trackingEnabled: false,
        sharingEnabled: false,
        historyEnabled: false,
      ),
      isNull,
    );
  });

  test('PATCH status omits flags passed as null (unknown)', () async {
    final s = _setUp((_) => _json(200, _ok({'tracking_enabled': false})));
    await s.source.updateMyStatus(
      trackingEnabled: false,
      sharingEnabled: null,
      historyEnabled: true,
    );
    _expectRequest(
      s.adapter,
      'PATCH',
      '/locations/me/status',
      body: {'tracking_enabled': false, 'history_enabled': true},
    );
  });

  test('POST /locations/update sends the payload', () async {
    final s = _setUp((_) => _json(201, _ok(null)));
    await s.source.uploadLocation(
      LocationUpdate(
        deviceId: 'eyye24-android-abc',
        eventUuid: 'uuid-1',
        latitude: 28.5,
        longitude: 77.25,
        accuracy: 9,
        recordedAt: DateTime.utc(2026, 11, 16, 7, 30),
        batteryLevel: 50,
      ),
    );
    _expectRequest(
      s.adapter,
      'POST',
      '/locations/update',
      body: {
        'device_id': 'eyye24-android-abc',
        'event_uuid': 'uuid-1',
        'latitude': 28.5,
        'longitude': 77.25,
        'accuracy': 9.0,
        'battery_level': 50,
        'recorded_at': '2026-11-16T07:30:00.000Z',
      },
    );
  });

  test('a rejected upload surfaces the backend message', () async {
    final s = _setUp(
      (_) => _json(422, {
        'success': false,
        'message': 'Location tracking is disabled.',
        'errors': {
          'device_id': ['The device is not registered.'],
        },
      }),
    );
    await expectLater(
      s.source.uploadLocation(
        LocationUpdate(
          deviceId: 'd',
          eventUuid: 'u',
          latitude: 1,
          longitude: 1,
          accuracy: 1,
          recordedAt: DateTime.utc(2026),
        ),
      ),
      throwsA(
        isA<ValidationException>().having(
          (e) => e.message,
          'message',
          'Location tracking is disabled.',
        ),
      ),
    );
  });

  test('GET /locations/me: a location, or null when none yet', () async {
    final s = _setUp(
      (_) => _json(
        200,
        _ok({'latitude': '28.4', 'longitude': '77.3', 'accuracy': 5}),
      ),
    );
    final mine = await s.source.fetchMyLocation();
    _expectRequest(s.adapter, 'GET', '/locations/me');
    expect(mine!.latitude, 28.4);

    s.adapter.respond = (_) => _json(200, _ok(null));
    expect(await s.source.fetchMyLocation(), isNull);
    s.adapter.respond = (_) => _json(200, _ok({'location': null}));
    expect(await s.source.fetchMyLocation(), isNull);
  });

  group('POST /locations/batch acknowledgement', () {
    LocationUpdate event(String uuid) => LocationUpdate(
      deviceId: 'eyye24-android-abc',
      eventUuid: uuid,
      latitude: 28.5,
      longitude: 77.25,
      accuracy: 9,
      recordedAt: DateTime.utc(2026, 11, 19, 7),
    );

    test('sends device_id once and the items without it, in order', () async {
      final s = _setUp((_) => _json(200, _ok(null)));
      await s.source.uploadBatch(
        deviceId: 'eyye24-android-abc',
        events: [event('a'), event('b')],
      );
      final body = jsonDecode(s.adapter.bodies.last) as Map<String, Object?>;
      expect(body['device_id'], 'eyye24-android-abc');
      final items = body['locations']! as List;
      expect(items.map((i) => (i as Map)['event_uuid']), ['a', 'b']);
      expect((items.first as Map).containsKey('device_id'), isFalse);
      expect(body.containsKey('user_id'), isFalse);
    });

    test('204 and a JSON envelope are acknowledgements', () async {
      final s = _setUp((_) => ResponseBody.fromString('', 204));
      await s.source.uploadBatch(deviceId: 'd', events: [event('a')]);
      s.adapter.respond = (_) => _json(201, {'success': true});
      await s.source.uploadBatch(deviceId: 'd', events: [event('a')]);
    });

    test('an HTML 200 (captive portal) or an empty 200 is NOT an '
        'acknowledgement — the queue must keep the events', () async {
      final s = _setUp(
        (_) => ResponseBody.fromString(
          '<html><body>Sign in to Wi-Fi</body></html>',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html'],
          },
        ),
      );
      await expectLater(
        s.source.uploadBatch(deviceId: 'd', events: [event('a')]),
        throwsA(isA<ServerException>()),
      );
      s.adapter.respond = (_) => ResponseBody.fromString('', 200);
      await expectLater(
        s.source.uploadBatch(deviceId: 'd', events: [event('a')]),
        throwsA(isA<ServerException>()),
      );
      s.adapter.respond = (_) =>
          _json(200, {'success': false, 'message': 'No'});
      await expectLater(
        s.source.uploadBatch(deviceId: 'd', events: [event('a')]),
        throwsA(isA<ServerException>()),
      );
    });
  });

  test('sharing: GET, PATCH global, PUT per family', () async {
    final s = _setUp(
      (_) => _json(
        200,
        _ok({
          'settings': {
            'tracking_enabled': true,
            'sharing_enabled': true,
            'history_enabled': false,
          },
          'families': [
            {
              'family_group_id': 12,
              'sharing_enabled': true,
              'consented_at': '2026-11-17T09:00:00.000000Z',
              'revoked_at': '2026-11-16T09:00:00.000000Z',
            },
          ],
        }),
      ),
    );
    final settings = await s.source.fetchSharing();
    _expectRequest(s.adapter, 'GET', '/locations/sharing');
    expect(settings.isSharedWith('12'), isTrue);

    await s.source.updateGlobalSharing(enabled: false);
    _expectRequest(
      s.adapter,
      'PATCH',
      '/locations/sharing',
      body: {'sharing_enabled': false},
    );

    await s.source.updateFamilySharing(familyId: '12', enabled: true);
    _expectRequest(
      s.adapter,
      'PUT',
      '/families/12/location-sharing',
      body: {'sharing_enabled': true},
    );
  });

  test('family locations, one member location, member tracking status — '
      'by account id', () async {
    final s = _setUp((options) {
      if (options.path.endsWith('/tracking-status')) {
        return _json(
          200,
          _ok({'last_recorded_at': '2026-11-16T07:30:00Z', 'is_stale': false}),
        );
      }
      if (options.path.endsWith('/location')) {
        return _json(200, _ok({'user_id': 2, 'latitude': 1, 'longitude': 2}));
      }
      return _json(
        200,
        _ok([
          {'user_id': 2, 'latitude': 1, 'longitude': 2},
        ]),
      );
    });

    expect(await s.source.fetchFamilyLocations('12'), hasLength(1));
    _expectRequest(s.adapter, 'GET', '/families/12/locations');

    final member = await s.source.fetchMemberLocation(
      familyId: '12',
      userId: '2',
    );
    _expectRequest(s.adapter, 'GET', '/families/12/members/2/location');
    expect(member!.userId, '2');

    final status = await s.source.fetchMemberTrackingStatus(
      familyId: '12',
      userId: '2',
    );
    _expectRequest(s.adapter, 'GET', '/families/12/members/2/tracking-status');
    expect(status.isStale, isFalse);
  });

  test(
    '403 on family locations is an authorization error (not empty)',
    () async {
      final s = _setUp(
        (_) => _json(403, {'success': false, 'message': 'Not a member.'}),
      );
      await expectLater(
        s.source.fetchFamilyLocations('12'),
        throwsA(
          isA<UnauthorizedException>().having(
            (e) => e.statusCode,
            'status',
            403,
          ),
        ),
      );
    },
  );

  test('success:false and unrecognisable bodies are server errors', () async {
    final s = _setUp((_) => _json(200, {'success': false, 'message': 'Nope'}));
    await expectLater(
      s.source.fetchMyStatus(),
      throwsA(isA<ServerException>().having((e) => e.message, 'msg', 'Nope')),
    );
    s.adapter.respond = (_) => _json(200, _ok({'unexpected': true}));
    await expectLater(
      s.source.fetchMyStatus(),
      throwsA(isA<ServerException>()),
    );
  });
}
