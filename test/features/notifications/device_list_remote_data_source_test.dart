import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/network/interceptors/auth_interceptor.dart';
import 'package:eyye24_app/features/notifications/data/device_list_remote_data_source.dart';
import 'package:eyye24_app/features/notifications/data/installation_id_store.dart';
import 'package:eyye24_app/features/notifications/domain/registered_device.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';

import '../../support/demo_test_doubles.dart' show FakeLocalStore;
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

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

({DeviceListRemoteDataSourceImpl source, _RecordingAdapter adapter}) _setUp(
  ResponseBody Function(RequestOptions) respond,
) {
  final local = FakeAuthLocalStorage()
    ..token = 'test-bearer'
    ..tokenType = 'Bearer';
  final adapter = _RecordingAdapter(respond);
  final dio = Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl))
    ..httpClientAdapter = adapter
    ..interceptors.add(AuthInterceptor(local));
  return (
    source: DeviceListRemoteDataSourceImpl(ApiClient(dio: dio)),
    adapter: adapter,
  );
}

/// A device in the confirmed response shape. Test values, not real ids.
Map<String, Object?> _device({
  Object? id = 31,
  Object? deviceId = 'eyye24-android-test-a',
  Object? deviceName = 'Android device',
  Object? platform = 'android',
  Object? appVersion = '1.0.0',
  Object? isActive = true,
  Object? lastSeenAt = '2026-10-21T08:15:30.000000Z',
}) => {
  'id': id,
  'device_id': deviceId,
  'device_name': deviceName,
  'platform': platform,
  'app_version': appVersion,
  'is_active': isActive,
  'last_seen_at': lastSeenAt,
};

Map<String, Object?> _list(List<Object?> items) => {
  'success': true,
  'data': items,
};

Future<Object?> _errorOf(Future<Object?> Function() call) async {
  try {
    await call();
    return null;
  } catch (e) {
    return e;
  }
}

void main() {
  group('GET /devices', () {
    test('GETs /devices with the Bearer token and no body', () async {
      final s = _setUp((_) => _json(200, _list([_device()])));
      await s.source.fetchDevices();

      final request = s.adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.uri.toString(), 'https://eyye24.com/api/v1/devices');
      expect(request.headers['Authorization'], 'Bearer test-bearer');
      expect(request.headers['Accept'], 'application/json');
      expect(s.adapter.bodies.single, isEmpty);
    });

    test('parses every confirmed field', () async {
      final s = _setUp((_) => _json(200, _list([_device()])));
      final device = (await s.source.fetchDevices()).single;

      expect(device.id, '31');
      expect(device.deviceId, 'eyye24-android-test-a');
      expect(device.deviceName, 'Android device');
      expect(device.platform, 'android');
      expect(device.appVersion, '1.0.0');
      expect(device.isActive, isTrue);
      expect(device.lastSeenAt, DateTime.utc(2026, 10, 21, 8, 15, 30));
      expect(device.lastSeenAt!.isUtc, isTrue);
    });

    test('keeps the server order, inactive devices included', () async {
      final s = _setUp(
        (_) => _json(
          200,
          _list([
            _device(id: 2, deviceId: 'b', isActive: false),
            _device(id: 1, deviceId: 'a'),
          ]),
        ),
      );
      final devices = await s.source.fetchDevices();
      expect([for (final d in devices) d.id], ['2', '1']);
      expect(devices.first.isActive, isFalse);
    });

    test('an empty list is a valid answer', () async {
      final s = _setUp((_) => _json(200, _list([])));
      expect(await s.source.fetchDevices(), isEmpty);
    });

    test('optional fields may be null, absent or empty; is_active null is '
        '"not reported"', () async {
      final s = _setUp(
        (_) => _json(
          200,
          _list([
            _device(
              deviceName: '  ',
              platform: null,
              appVersion: null,
              isActive: null,
              lastSeenAt: null,
            ),
            {'id': '9', 'device_id': 'only-ids'},
          ]),
        ),
      );
      final devices = await s.source.fetchDevices();
      for (final device in devices) {
        expect(device.deviceName, isNull);
        expect(device.platform, isNull);
        expect(device.appVersion, isNull);
        expect(device.isActive, isNull);
        expect(device.lastSeenAt, isNull);
      }
      expect(devices.last.id, '9');
    });

    test('a last_seen_at without a zone is read as UTC', () async {
      final s = _setUp(
        (_) => _json(200, _list([_device(lastSeenAt: '2026-10-21 08:15:30')])),
      );
      final device = (await s.source.fetchDevices()).single;
      expect(device.lastSeenAt, DateTime.utc(2026, 10, 21, 8, 15, 30));
    });

    test('an fcm_token in the response is ignored and never kept', () async {
      const secret = 'fake-fcm-token-must-not-leak';
      final s = _setUp(
        (_) => _json(200, _list([
          {..._device(), 'fcm_token': secret},
        ])),
      );
      final device = (await s.source.fetchDevices()).single;
      expect(device.toString(), isNot(contains(secret)));
      expect(
        [
          device.id,
          device.deviceId,
          device.deviceName,
          device.platform,
          device.appVersion,
        ],
        isNot(contains(secret)),
      );
    });

    test('a malformed response or item is an error, never a partial list', () async {
      final bodies = <String, Object>{
        'not JSON': 'oops',
        'data is not a list': {'success': true, 'data': {}},
        'data missing': {'success': true},
        'item not an object': _list([_device(), 'nope']),
        'id missing': _list([_device(id: null)]),
        'id zero': _list([_device(id: 0)]),
        'id empty': _list([_device(id: ' ')]),
        'device_id missing': _list([_device(deviceId: null)]),
        'device_id not a string': _list([_device(deviceId: 15)]),
        'is_active not a bool': _list([_device(isActive: 1)]),
        'last_seen_at unparseable': _list([_device(lastSeenAt: 'yesterday')]),
        'device_name not a string': _list([_device(deviceName: 5)]),
      };
      for (final entry in bodies.entries) {
        final s = _setUp(
          (_) => entry.value is String
              ? ResponseBody.fromString(entry.value as String, 200)
              : _json(200, entry.value),
        );
        final error = await _errorOf(s.source.fetchDevices);
        expect(error, isA<ServerException>(), reason: entry.key);
        expect(
          error.toString(),
          'The server returned an unexpected response.',
          reason: entry.key,
        );
      }
    });

    test('success:false shows the backend message', () async {
      final s = _setUp(
        (_) => _json(200, {'success': false, 'message': 'Not allowed.'}),
      );
      expect((await _errorOf(s.source.fetchDevices)).toString(), 'Not allowed.');
    });

    test('HTTP errors map to the usual exceptions', () async {
      final cases = <int, Matcher>{
        401: isA<UnauthorizedException>(),
        403: isA<UnauthorizedException>(),
        404: isA<ServerException>(),
        429: isA<ServerException>(),
        500: isA<ServerException>(),
      };
      for (final entry in cases.entries) {
        final s = _setUp((_) => _json(entry.key, {'message': 'Failed.'}));
        expect(
          await _errorOf(s.source.fetchDevices),
          entry.value,
          reason: '${entry.key}',
        );
      }
    });
  });

  test('RegisteredDevice.fromJson keeps a string id as sent', () {
    final device = RegisteredDevice.fromJson(_device(id: 'abc-1'));
    expect(device.id, 'abc-1');
  });

  group('flag', () {
    test('EYYE24_DEVICE_LIST_API is OFF by default: no provider, no call', () {
      expect(AppConfig.deviceListApiEnabled, isFalse);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(deviceListApiEnabledProvider), isFalse);
      expect(container.read(deviceListRemoteDataSourceProvider), isNull);
    });

    test('on, the provider is the HTTP implementation', () {
      final container = ProviderContainer(
        overrides: [deviceListApiEnabledProvider.overrideWithValue(true)],
      );
      addTearDown(container.dispose);
      expect(
        container.read(deviceListRemoteDataSourceProvider),
        isA<DeviceListRemoteDataSourceImpl>(),
      );
    });
  });

  group('InstallationIdStore.readExisting', () {
    test('never creates an id', () async {
      final store = FakeLocalStore();
      final ids = InstallationIdStore(store, random: Random(1));
      expect(await ids.readExisting(), isNull);
      expect(store.values, isEmpty);
    });

    test('returns the stored id, and the one read() created', () async {
      final store = FakeLocalStore()
        ..values[InstallationIdStore.storageKey] = 'eyye24-android-stored';
      expect(
        await InstallationIdStore(store).readExisting(),
        'eyye24-android-stored',
      );

      final fresh = InstallationIdStore(FakeLocalStore(), random: Random(1));
      final created = await fresh.read(platform: 'android');
      expect(await fresh.readExisting(), created);
    });
  });
}
