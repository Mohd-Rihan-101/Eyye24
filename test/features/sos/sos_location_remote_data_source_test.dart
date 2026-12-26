import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/features/location/domain/location_update.dart';
import 'package:eyye24_app/features/sos/data/sos_location_remote_data_source.dart';
import 'package:eyye24_app/features/sos/domain/sos_alert.dart';

// Fake HTTP only, with the shapes of the backend's LocationAdvancedController
// (sosTrail, sosStatus, sosLocation). Made-up places.

class _Adapter implements HttpClientAdapter {
  _Adapter(this.status, this.body);

  final int status;
  final Object body;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

(SosLocationRemoteDataSourceImpl, _Adapter) _setUp(int status, Object body) {
  final adapter = _Adapter(status, body);
  final dio = Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl))
    ..httpClientAdapter = adapter;
  return (SosLocationRemoteDataSourceImpl(ApiClient(dio: dio)), adapter);
}

/// A raw `sos_locations` row: decimals as strings, no zone in the times.
Map<String, Object?> _row([Map<String, Object?> changes = const {}]) => {
  'id': 1,
  'sos_alert_id': 501,
  'user_id': 10,
  'user_device_id': 3,
  'event_uuid': '3f2b8c1e-9a4d-4e7b-8c2a-5d6e7f8a9b0c',
  'latitude': '28.4595000',
  'longitude': '77.0266000',
  'accuracy': '12.50',
  'recorded_at': '2026-12-24 10:00:00.000',
  ...changes,
};

Map<String, Object?> _trail(List<Object?> rows, {Object? lastPage = 1}) => {
  'success': true,
  'data': {
    'current_page': 1,
    'data': rows,
    'last_page': lastPage,
    'per_page': 100,
  },
};

Map<String, Object?> _status([Map<String, Object?> changes = const {}]) => {
  'success': true,
  'data': {
    'sos_id': 501,
    'status': 'active',
    'last_recorded_at': '2026-12-24 10:00:00.000',
    'is_stale': false,
    ...changes,
  },
};

void main() {
  group('trail', () {
    test(
      'path, page, string decimals, and times without a zone as UTC',
      () async {
        final (source, adapter) = _setUp(200, _trail([_row()], lastPage: 3));
        final page = await source.fetchTrailPage(
          familyId: '12',
          sosId: '501',
          page: 2,
        );

        final request = adapter.requests.single;
        expect(request.method, 'GET');
        expect(request.uri.path, endsWith('/families/12/sos/501/locations'));
        expect(request.uri.queryParameters, {'page': '2'});
        expect(page.lastPage, 3);
        final point = page.newest!;
        expect(point.latitude, 28.4595);
        expect(point.longitude, 77.0266);
        expect(point.accuracy, 12.5);
        expect(point.recordedAt, DateTime.utc(2026, 12, 24, 10));
        expect(point.recordedAt.isUtc, isTrue);
      },
    );

    test('the newest position is the last row', () async {
      final (source, _) = _setUp(
        200,
        _trail([
          _row(),
          _row({'latitude': '28.5', 'recorded_at': '2026-12-24 10:00:20'}),
        ]),
      );
      final page = await source.fetchTrailPage(familyId: '12', sosId: '501');
      expect(page.newest!.latitude, 28.5);
    });

    test('empty', () async {
      final (source, _) = _setUp(200, _trail([]));
      final page = await source.fetchTrailPage(familyId: '12', sosId: '501');
      expect(page.newest, isNull);
      expect(page.lastPage, 1);
    });

    test('an unusable accuracy is left out', () async {
      final (source, _) = _setUp(
        200,
        _trail([
          _row({'accuracy': 'x'}),
        ]),
      );
      final page = await source.fetchTrailPage(familyId: '12', sosId: '501');
      expect(page.newest!.accuracy, isNull);
    });

    for (final (name, body) in [
      (
        'latitude out of range',
        _trail([
          _row({'latitude': '91'}),
        ]),
      ),
      (
        'no longitude',
        _trail([
          _row({'longitude': null}),
        ]),
      ),
      (
        'no time',
        _trail([
          _row({'recorded_at': null}),
        ]),
      ),
      ('row not an object', _trail(['x'])),
      ('no last_page', _trail([_row()], lastPage: null)),
      ('data not a paginator', {'success': true, 'data': []}),
      ('success false', {'success': false, 'message': 'SQLSTATE secret'}),
    ]) {
      test('unreadable ($name): an error, never a guess', () async {
        final (source, _) = _setUp(200, body);
        await expectLater(
          source.fetchTrailPage(familyId: '12', sosId: '501'),
          throwsA(
            isA<ServerException>().having(
              (e) => e.message,
              'message',
              isNot(contains('SQLSTATE')),
            ),
          ),
        );
      });
    }
  });

  group('tracking status', () {
    test('path and fields', () async {
      final (source, adapter) = _setUp(200, _status());
      final status = await source.fetchTrackingStatus(
        familyId: '12',
        sosId: '501',
      );
      expect(
        adapter.requests.single.uri.path,
        endsWith('/families/12/sos/501/tracking-status'),
      );
      expect(status.status, SosStatus.active);
      expect(status.isStale, isFalse);
      expect(status.lastRecordedAt, DateTime.utc(2026, 12, 24, 10));
    });

    test('no position yet', () async {
      final (source, _) = _setUp(
        200,
        _status({'last_recorded_at': null, 'is_stale': true}),
      );
      final status = await source.fetchTrackingStatus(
        familyId: '12',
        sosId: '501',
      );
      expect(status.lastRecordedAt, isNull);
      expect(status.isStale, isTrue);
    });

    for (final (name, change) in [
      ('another alert', {'sos_id': 502}),
      ('unknown status', {'status': 'paused'}),
      ('is_stale missing', {'is_stale': null}),
    ]) {
      test('unreadable ($name): an error', () async {
        final (source, _) = _setUp(200, _status(change));
        await expectLater(
          source.fetchTrackingStatus(familyId: '12', sosId: '501'),
          throwsA(isA<ServerException>()),
        );
      });
    }
  });

  group('upload', () {
    final update = LocationUpdate(
      deviceId: 'eyye24-android-test',
      eventUuid: '3f2b8c1e-9a4d-4e7b-8c2a-5d6e7f8a9b0c',
      latitude: 28.4595,
      longitude: 77.0266,
      accuracy: 12.345,
      recordedAt: DateTime.utc(2026, 12, 24, 10).toLocal(),
    );
    Future<void> send(SosLocationRemoteDataSource source) =>
        source.uploadPoint(familyId: '12', sosId: '501', update: update);

    test('one POST to that alert, with only what the server stores and the '
        'time in UTC', () async {
      final (source, adapter) = _setUp(200, {
        'success': true,
        'data': {'sos_location_id': 9},
      });
      await send(source);
      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/families/12/sos/501/locations');
      expect(request.data, {
        'device_id': 'eyye24-android-test',
        'event_uuid': '3f2b8c1e-9a4d-4e7b-8c2a-5d6e7f8a9b0c',
        'latitude': 28.4595,
        'longitude': 77.0266,
        'accuracy': 12.35,
        'recorded_at': '2026-12-24T10:00:00.000Z',
      });
    });

    test('an answer that is not a success is an error', () async {
      for (final body in [
        {'success': false, 'data': <String, Object>{}},
        'maintenance',
      ]) {
        final (source, _) = _setUp(200, body);
        await expectLater(send(source), throwsA(isA<ServerException>()));
      }
    });

    test('every refusal keeps what the sender needs to react', () async {
      for (final code in [401, 403]) {
        final (source, _) = _setUp(code, {'message': 'no'});
        await expectLater(
          send(source),
          throwsA(
            isA<UnauthorizedException>().having(
              (e) => e.statusCode,
              'code',
              code,
            ),
          ),
        );
      }
      for (final code in [404, 409, 500]) {
        final (source, _) = _setUp(code, {'message': 'no'});
        await expectLater(
          send(source),
          throwsA(
            isA<ServerException>().having((e) => e.statusCode, 'code', code),
          ),
        );
      }
      final (invalid, _) = _setUp(422, {'message': 'no'});
      await expectLater(send(invalid), throwsA(isA<ValidationException>()));
      final (busy, _) = _setUp(429, {'message': 'no', 'retry_after': 30});
      await expectLater(
        send(busy),
        throwsA(
          isA<ServerException>().having(
            (e) => e.retryAfterSeconds,
            'retry after',
            30,
          ),
        ),
      );
    });
  });

  test('401 and 403 keep their code; 404, 429 and 500 too', () async {
    for (final code in [401, 403]) {
      final (source, _) = _setUp(code, {'message': 'no'});
      await expectLater(
        source.fetchTrackingStatus(familyId: '12', sosId: '501'),
        throwsA(
          isA<UnauthorizedException>().having(
            (e) => e.statusCode,
            'code',
            code,
          ),
        ),
      );
    }
    for (final code in [404, 429, 500]) {
      final (source, _) = _setUp(code, {'message': 'no'});
      await expectLater(
        source.fetchTrailPage(familyId: '12', sosId: '501'),
        throwsA(
          isA<ServerException>().having((e) => e.statusCode, 'code', code),
        ),
      );
    }
  });
}
