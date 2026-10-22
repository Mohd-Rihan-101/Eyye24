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
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/features/notifications/data/device_token_remote_data_source.dart';
import 'package:eyye24_app/features/notifications/data/installation_id_store.dart';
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

const _fcmToken = 'fake-fcm-token-for-tests';

({
  DeviceTokenRemoteDataSourceImpl source,
  _RecordingAdapter adapter,
  FakeLocalStore store,
})
_setUp(ResponseBody Function(RequestOptions) respond, {FakeLocalStore? store}) {
  final local = FakeAuthLocalStorage()
    ..token = 'test-bearer'
    ..tokenType = 'Bearer';
  final adapter = _RecordingAdapter(respond);
  final dio = Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl))
    ..httpClientAdapter = adapter
    ..interceptors.add(AuthInterceptor(local));
  final localStore = store ?? FakeLocalStore();
  return (
    source: DeviceTokenRemoteDataSourceImpl(
      ApiClient(dio: dio),
      installationIds: InstallationIdStore(localStore, random: Random(1)),
      appVersion: '1.0.0',
    ),
    adapter: adapter,
    store: localStore,
  );
}

Map<String, Object?> _registered({Object? id = 7, Object? deviceId}) => {
  'success': true,
  'message': 'Device registered.',
  'data': {'id': id, 'device_id': ?deviceId, 'platform': 'android'},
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
  group('POST /devices/register', () {
    test('sends exactly the documented body with the Bearer token and '
        'returns data.id (the database id)', () async {
      final s = _setUp((_) => _json(200, _registered(id: 7)));

      final id = await s.source.register(token: _fcmToken, platform: 'android');

      final request = s.adapter.requests.single;
      expect(request.method, 'POST');
      expect(
        request.uri.toString(),
        'https://eyye24.com/api/v1/devices/register',
      );
      expect(request.headers['Authorization'], 'Bearer test-bearer');
      expect(request.headers['Accept'], 'application/json');
      final body = jsonDecode(s.adapter.bodies.single) as Map<String, dynamic>;
      expect(body.keys.toSet(), {
        'device_id',
        'device_name',
        'platform',
        'fcm_token',
        'app_version',
      });
      expect(body['fcm_token'], _fcmToken);
      expect(body['platform'], 'android');
      expect(body['device_name'], 'Android device');
      expect(body['app_version'], '1.0.0');
      expect(
        body['device_id'],
        matches(RegExp(r'^eyye24-android-[0-9a-f]{32}$')),
      );
      expect(id, '7');
    });

    test('the installation id is generated once, stored, and reused (also '
        'after a restart)', () async {
      final store = FakeLocalStore();
      final first = _setUp((_) => _json(200, _registered()), store: store);
      await first.source.register(token: _fcmToken, platform: 'android');
      await first.source.register(token: _fcmToken, platform: 'android');
      final sent = [
        for (final b in first.adapter.bodies)
          (jsonDecode(b) as Map)['device_id'],
      ];
      expect(sent[0], sent[1]);
      expect(store.values[InstallationIdStore.storageKey], sent[0]);

      final restarted = _setUp((_) => _json(200, _registered()), store: store);
      await restarted.source.register(token: _fcmToken, platform: 'android');
      expect(
        (jsonDecode(restarted.adapter.bodies.single) as Map)['device_id'],
        sent[0],
      );
    });

    test('data.device_id equal to the installation id is accepted; data.id '
        'is still what is returned', () async {
      final store = FakeLocalStore()
        ..values[InstallationIdStore.storageKey] = 'eyye24-android-abc';
      final s = _setUp(
        (_) => _json(200, _registered(id: 12, deviceId: 'eyye24-android-abc')),
        store: store,
      );
      expect(
        await s.source.register(token: _fcmToken, platform: 'android'),
        '12',
      );
    });

    test('a data.device_id that is NOT this installation is rejected (ids '
        'must never be confused)', () async {
      final store = FakeLocalStore()
        ..values[InstallationIdStore.storageKey] = 'eyye24-android-abc';
      final s = _setUp(
        (_) => _json(200, _registered(id: 12, deviceId: 'someone-else')),
        store: store,
      );
      final error = await _errorOf(
        () => s.source.register(token: _fcmToken, platform: 'android'),
      );
      expect(error, isA<ServerException>());
    });

    test('a string data.id is kept as sent', () async {
      final s = _setUp((_) => _json(200, _registered(id: 'abc-9')));
      expect(
        await s.source.register(token: _fcmToken, platform: 'android'),
        'abc-9',
      );
    });

    test('a missing/invalid data.id or data block is an error, never a '
        'made-up id', () async {
      for (final body in <Object>[
        _registered(id: null),
        _registered(id: 0),
        _registered(id: ''),
        {'success': true, 'data': null},
        {'success': true},
        {'success': false, 'message': 'Could not register.'},
        ['not', 'an', 'object'],
      ]) {
        final s = _setUp((_) => _json(200, body));
        final error = await _errorOf(
          () => s.source.register(token: _fcmToken, platform: 'android'),
        );
        expect(error, isA<ServerException>(), reason: '$body');
      }
    });

    test('HTTP errors map to the usual exceptions, and none of them carries '
        'the FCM token', () async {
      final cases = <int, Matcher>{
        401: isA<UnauthorizedException>(),
        403: isA<UnauthorizedException>(),
        404: isA<ServerException>(),
        409: isA<ServerException>(),
        422: isA<ValidationException>(),
        429: isA<ServerException>(),
        500: isA<ServerException>(),
      };
      for (final entry in cases.entries) {
        final s = _setUp(
          (_) => _json(entry.key, {
            'message': 'Failed (${entry.key}).',
            'errors': {
              'fcm_token': ['The fcm token field is invalid.'],
            },
          }),
        );
        final error = await _errorOf(
          () => s.source.register(token: _fcmToken, platform: 'android'),
        );
        expect(error, entry.value, reason: '${entry.key}');
        expect(error.toString(), isNot(contains(_fcmToken)));
      }
    });
  });

  group('DELETE /devices/{id}', () {
    test('uses the database id in the path, with the Bearer token', () async {
      final s = _setUp(
        (_) => _json(200, {'success': true, 'message': 'Device deactivated.'}),
      );
      await s.source.unregister(deviceId: '7');

      final request = s.adapter.requests.single;
      expect(request.method, 'DELETE');
      expect(request.uri.toString(), 'https://eyye24.com/api/v1/devices/7');
      expect(request.headers['Authorization'], 'Bearer test-bearer');
    });

    test('204 with no body is success', () async {
      final s = _setUp((_) => ResponseBody.fromString('', 204));
      await s.source.unregister(deviceId: '7');
    });

    test('404 and success:false are errors (the controller treats 404 as '
        'already deleted)', () async {
      final notFound = _setUp((_) => _json(404, {'message': 'Not found.'}));
      final error = await _errorOf(
        () => notFound.source.unregister(deviceId: '7'),
      );
      expect((error as ServerException).statusCode, 404);

      final refused = _setUp(
        (_) => _json(200, {'success': false, 'message': 'Not your device.'}),
      );
      expect(
        (await _errorOf(
          () => refused.source.unregister(deviceId: '7'),
        )).toString(),
        'Not your device.',
      );
    });
  });

  test('the provider is wired to the HTTP implementation', () {
    final container = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(FakeLocalStore())],
    );
    addTearDown(container.dispose);
    expect(
      container.read(deviceTokenRemoteDataSourceProvider),
      isA<DeviceTokenRemoteDataSourceImpl>(),
    );
  });

  test('device names are generic labels', () {
    expect(
      DeviceTokenRemoteDataSourceImpl.deviceNameFor('android'),
      'Android device',
    );
    expect(DeviceTokenRemoteDataSourceImpl.deviceNameFor('ios'), 'iOS device');
    expect(
      DeviceTokenRemoteDataSourceImpl.deviceNameFor('web'),
      'Mobile device',
    );
  });
}
