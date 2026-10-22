import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/network/interceptors/auth_interceptor.dart';
import 'package:eyye24_app/features/profile/data/profile_remote_data_source.dart';
import 'package:eyye24_app/features/profile/domain/profile_update.dart';

import '../auth/test_doubles.dart';

/// Records the outgoing request (and its body) and answers with [respond].
class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.respond);

  ResponseBody Function(RequestOptions options) respond;
  RequestOptions? request;
  String body = '';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
    if (requestStream != null) {
      final bytes = await requestStream.expand((chunk) => chunk).toList();
      body = latin1.decode(bytes);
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

({ProfileRemoteDataSourceImpl source, _RecordingAdapter adapter}) _setUp({
  ResponseBody Function(RequestOptions)? respond,
  String? token = 'test-token',
}) {
  final local = FakeAuthLocalStorage()
    ..token = token
    ..tokenType = 'Bearer';
  final adapter = _RecordingAdapter(
    respond ?? (_) => _json(200, {'success': true, 'data': {}}),
  );
  final dio = Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl))
    ..httpClientAdapter = adapter
    ..interceptors.add(AuthInterceptor(local));
  return (
    source: ProfileRemoteDataSourceImpl(ApiClient(dio: dio)),
    adapter: adapter,
  );
}

const _request = ProfileUpdateRequest(
  name: 'Asha Verma',
  ageGroup: ProfileAgeGroup.adult,
  gender: ProfileGender.female,
  relationship: ProfileRelationship.mother,
);

void main() {
  group('POST /profile request', () {
    test('POSTs multipart/form-data to https://eyye24.com/api/v1/profile '
        'with Bearer auth and Accept: application/json', () async {
      final t = _setUp();
      await t.source.updateProfile(_request);

      final req = t.adapter.request!;
      expect(req.method, 'POST');
      expect(req.uri.toString(), 'https://eyye24.com/api/v1/profile');
      expect(req.headers['Authorization'], 'Bearer test-token');
      expect(req.headers['Accept'], 'application/json');
      final contentType =
          req.contentType ?? req.headers[Headers.contentTypeHeader] as String?;
      expect(contentType, startsWith('multipart/form-data; boundary='));
    });

    test('sends exact field names and lowercase enum values', () async {
      final t = _setUp();
      await t.source.updateProfile(_request);

      final body = t.adapter.body;
      expect(body, contains('name="name"\r\n\r\nAsha Verma\r\n'));
      expect(body, contains('name="age_group"\r\n\r\nadult\r\n'));
      expect(body, contains('name="gender"\r\n\r\nfemale\r\n'));
      expect(body, contains('name="relationship"\r\n\r\nmother\r\n'));
    });

    test('no photo and no gender -> both fields omitted entirely', () async {
      final t = _setUp();
      await t.source.updateProfile(
        const ProfileUpdateRequest(
          name: 'Asha',
          ageGroup: ProfileAgeGroup.teen,
          relationship: ProfileRelationship.daughter,
        ),
      );

      expect(t.adapter.body, isNot(contains('profile_photo')));
      expect(t.adapter.body, isNot(contains('name="gender"')));
      expect(t.adapter.body, contains('name="age_group"\r\n\r\nteen\r\n'));
    });

    test('photo is sent in the same request as the profile_photo file part', () async {
      final dir = Directory.systemTemp.createTempSync('eyye24_profile_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/me.png')..writeAsBytesSync([1, 2, 3, 4]);

      final t = _setUp();
      await t.source.updateProfile(
        ProfileUpdateRequest(
          name: 'Asha',
          ageGroup: ProfileAgeGroup.adult,
          relationship: ProfileRelationship.mother,
          photo: ProfilePhotoFile(
            path: file.path,
            fileName: 'me.png',
            sizeBytes: 4,
          ),
        ),
      );

      final body = t.adapter.body;
      expect(
        body,
        contains('name="profile_photo"; filename="me.png"\r\n'
            'content-type: image/png'),
      );
      expect(body, contains('name="name"\r\n\r\nAsha\r\n'));
    });
  });

  group('POST /profile errors map through the existing network mapper', () {
    Future<Object?> fail(ResponseBody Function(RequestOptions) respond) async {
      try {
        await _setUp(respond: respond).source.updateProfile(_request);
        return null;
      } catch (e) {
        return e;
      }
    }

    test('401 -> UnauthorizedException(401)', () async {
      final e = await fail((_) => _json(401, {'message': 'Unauthenticated.'}));
      expect(e, isA<UnauthorizedException>());
      expect((e as UnauthorizedException).statusCode, 401);
    });

    test('403 -> UnauthorizedException(403) with backend message', () async {
      final e = await fail((_) => _json(403, {'message': 'Account blocked.'}));
      expect((e as UnauthorizedException).statusCode, 403);
      expect(e.message, 'Account blocked.');
    });

    test('422 -> ValidationException with per-field errors', () async {
      final e = await fail(
        (_) => _json(422, {
          'success': false,
          'message': 'The name field must be at least 2 characters.',
          'errors': {
            'name': ['The name field must be at least 2 characters.'],
            'profile_photo': 'The profile photo must be an image.',
          },
        }),
      );
      expect(e, isA<ValidationException>());
      final v = e as ValidationException;
      expect(v.message, 'The name field must be at least 2 characters.');
      expect(v.fieldErrors['name'], [
        'The name field must be at least 2 characters.',
      ]);
      expect(v.fieldErrors['profile_photo'], [
        'The profile photo must be an image.',
      ]);
    });

    test('429 -> ServerException with retry_after', () async {
      final e = await fail(
        (_) => _json(429, {'message': 'Too many requests.', 'retry_after': 30}),
      );
      expect((e as ServerException).statusCode, 429);
      expect(e.retryAfterSeconds, 30);
    });

    test('500 -> ServerException(500)', () async {
      final e = await fail((_) => _json(500, {'message': 'Server Error'}));
      expect((e as ServerException).statusCode, 500);
    });

    test('connection error -> NetworkException', () async {
      final e = await fail(
        (o) => throw DioException(
          requestOptions: o,
          type: DioExceptionType.connectionError,
        ),
      );
      expect(e, isA<NetworkException>());
    });

    test('timeout -> RequestTimeoutException', () async {
      final e = await fail(
        (o) => throw DioException(
          requestOptions: o,
          type: DioExceptionType.sendTimeout,
        ),
      );
      expect(e, isA<RequestTimeoutException>());
    });
  });
}
