import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/network/interceptors/auth_interceptor.dart';
import 'package:eyye24_app/features/family/data/family_remote_data_source.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';

import '../auth/test_doubles.dart';
import 'family_member_test.dart' show brotherJson, ownerJson;

/// Records every outgoing request (and its body) and answers with [respond].
class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.respond);

  ResponseBody Function(RequestOptions options) respond;
  final List<RequestOptions> requests = [];
  String body = '';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (requestStream != null) {
      final bytes = await requestStream.expand((chunk) => chunk).toList();
      body = utf8.decode(bytes);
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

ResponseBody _html(int status) => ResponseBody.fromString(
  '<!DOCTYPE html><html><body><h1>Server Error</h1></body></html>',
  status,
  headers: {
    Headers.contentTypeHeader: ['text/html; charset=UTF-8'],
  },
);

const _family = {
  'id': 12,
  'name': 'Chauhan Family',
  'type': 'home',
  'owner_id': 7,
  'is_owner': true,
  'my_permission': 'admin',
  'members_count': 1,
  'join_code': 'AB12CD',
  'join_code_enabled': true,
  'created_at': '2026-10-01T09:30:00.000000Z',
};

({FamilyRemoteDataSourceImpl source, _RecordingAdapter adapter}) _setUp(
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
    source: FamilyRemoteDataSourceImpl(ApiClient(dio: dio)),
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
  group('POST /families', () {
    test('POSTs JSON {name, type} to https://eyye24.com/api/v1/families '
        'with the stored Bearer token', () async {
      final t = _setUp(
        (_) => _json(201, {
          'success': true,
          'message': 'Family created successfully.',
          'data': _family,
        }),
      );

      final family = await t.source.createFamily(
        name: 'Chauhan Family',
        type: GroupType.home,
      );

      expect(t.adapter.requests, hasLength(1));
      final req = t.adapter.requests.single;
      expect(req.method, 'POST');
      expect(req.uri.toString(), 'https://eyye24.com/api/v1/families');
      expect(req.headers['Authorization'], 'Bearer test-token');
      expect(req.headers['Accept'], 'application/json');
      expect(req.contentType, startsWith('application/json'));
      expect(jsonDecode(t.adapter.body), {
        'name': 'Chauhan Family',
        'type': 'home',
      });

      // The returned family is the backend's, not an echo of the input.
      expect(family.id, '12');
      expect(family.name, 'Chauhan Family');
      expect(family.type, GroupType.home);
      expect(family.membersCount, 1);
    });

    test('sends each allowed type as its lowercase API value', () async {
      for (final type in GroupType.values) {
        final t = _setUp((_) => _json(201, {'success': true, 'data': _family}));
        await t.source.createFamily(name: 'X', type: type);
        expect(jsonDecode(t.adapter.body)['type'], type.name);
      }
    });

    test('2xx with success:false is an error carrying the message', () async {
      final t = _setUp(
        (_) => _json(200, {'success': false, 'message': 'Limit reached.'}),
      );
      final e = await _errorOf(
        () => t.source.createFamily(name: 'X', type: GroupType.home),
      );
      expect(e, isA<ServerException>());
      expect((e as ServerException).message, 'Limit reached.');
    });

    for (final (label, body) in <(String, Object)>[
      ('no data object', {'success': true, 'message': 'ok'}),
      ('data is a list', {'success': true, 'data': <Object>[]}),
      (
        'data has no id',
        {
          'success': true,
          'data': {'name': 'X'},
        },
      ),
      (
        'data has no name',
        {
          'success': true,
          'data': {'id': 3},
        },
      ),
    ]) {
      test('201 with $label is reported, not turned into a family', () async {
        final t = _setUp((_) => _json(201, body));
        final e = await _errorOf(
          () => t.source.createFamily(name: 'X', type: GroupType.home),
        );
        expect(e, isA<ServerException>());
      });
    }

    test('a 200 HTML page is reported as an unexpected response', () async {
      final t = _setUp((_) => _html(200));
      final e = await _errorOf(
        () => t.source.createFamily(name: 'X', type: GroupType.home),
      );
      expect(e, isA<ServerException>());
    });

    test('401 -> UnauthorizedException(401)', () async {
      final t = _setUp((_) => _json(401, {'message': 'Unauthenticated.'}));
      final e = await _errorOf(
        () => t.source.createFamily(name: 'X', type: GroupType.home),
      );
      expect((e as UnauthorizedException).statusCode, 401);
    });

    test('403 -> UnauthorizedException(403) with backend message', () async {
      final t = _setUp((_) => _json(403, {'message': 'Not allowed.'}));
      final e = await _errorOf(
        () => t.source.createFamily(name: 'X', type: GroupType.home),
      );
      expect((e as UnauthorizedException).statusCode, 403);
      expect(e.message, 'Not allowed.');
    });

    test('409 -> ServerException(409) with backend message', () async {
      final t = _setUp(
        (_) => _json(409, {'message': 'You already have this family.'}),
      );
      final e = await _errorOf(
        () => t.source.createFamily(name: 'X', type: GroupType.home),
      );
      expect((e as ServerException).statusCode, 409);
      expect(e.message, 'You already have this family.');
    });

    test('422 -> ValidationException with per-field errors', () async {
      final t = _setUp(
        (_) => _json(422, {
          'success': false,
          'message': 'The name field is required.',
          'errors': {
            'name': ['The name field is required.'],
            'type': ['The selected type is invalid.'],
          },
        }),
      );
      final e = await _errorOf(
        () => t.source.createFamily(name: 'X', type: GroupType.home),
      );
      final v = e as ValidationException;
      expect(v.fieldErrors['name'], ['The name field is required.']);
      expect(v.fieldErrors['type'], ['The selected type is invalid.']);
    });

    test('429 -> ServerException with retry_after', () async {
      final t = _setUp(
        (_) => _json(429, {'message': 'Too many requests.', 'retry_after': 30}),
      );
      final e = await _errorOf(
        () => t.source.createFamily(name: 'X', type: GroupType.home),
      );
      expect((e as ServerException).statusCode, 429);
      expect(e.retryAfterSeconds, 30);
    });

    test('500 HTML error page -> ServerException(500), no crash', () async {
      final t = _setUp((_) => _html(500));
      final e = await _errorOf(
        () => t.source.createFamily(name: 'X', type: GroupType.home),
      );
      expect((e as ServerException).statusCode, 500);
    });

    test('a connection failure is NOT retried — exactly one POST', () async {
      final t = _setUp(
        (o) => throw DioException(
          requestOptions: o,
          type: DioExceptionType.connectionError,
        ),
      );
      final e = await _errorOf(
        () => t.source.createFamily(name: 'X', type: GroupType.home),
      );
      expect(e, isA<NetworkException>());
      expect(t.adapter.requests, hasLength(1));
    });

    test('timeout -> RequestTimeoutException, exactly one POST', () async {
      final t = _setUp(
        (o) => throw DioException(
          requestOptions: o,
          type: DioExceptionType.receiveTimeout,
        ),
      );
      final e = await _errorOf(
        () => t.source.createFamily(name: 'X', type: GroupType.home),
      );
      expect(e, isA<RequestTimeoutException>());
      expect(t.adapter.requests, hasLength(1));
    });
  });

  group('GET /families/{id}/members', () {
    test('GETs the selected family\'s members with the Bearer token and '
        'parses the verified envelope', () async {
      final t = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': [ownerJson, brotherJson],
        }),
      );

      final members = await t.source.fetchMembers('10');

      final req = t.adapter.requests.single;
      expect(req.method, 'GET');
      expect(
        req.uri.toString(),
        'https://eyye24.com/api/v1/families/10/members',
      );
      expect(req.headers['Authorization'], 'Bearer test-token');
      expect(req.headers['Accept'], 'application/json');

      expect(members.map((m) => m.id), ['10', '11']);
      expect(members.map((m) => m.userId), ['11', '13']);
      expect(members.map((m) => m.displayName), ['Mohd Rihan', 'Rihan']);
      expect(members.map((m) => m.isOwner), [true, false]);
    });

    test('uses whichever family ID it is given', () async {
      final t = _setUp(
        (_) => _json(200, {'success': true, 'data': <Object>[]}),
      );
      await t.source.fetchMembers('12');
      expect(t.adapter.requests.single.uri.path, '/api/v1/families/12/members');
    });

    test('an empty list is a valid, empty result', () async {
      final t = _setUp(
        (_) => _json(200, {'success': true, 'data': <Object>[]}),
      );
      expect(await t.source.fetchMembers('10'), isEmpty);
    });

    for (final (label, body) in <(String, Object)>[
      ('no data key', {'success': true}),
      (
        'data is an object',
        {
          'success': true,
          'data': {'members': <Object>[]},
        },
      ),
      (
        'an item is not an object',
        {
          'success': true,
          'data': [ownerJson, 7],
        },
      ),
      (
        'an item has no member_id',
        {
          'success': true,
          'data': [
            {
              'user': {'id': 1, 'name': 'A'},
            },
          ],
        },
      ),
      ('success is false', {'success': false, 'data': <Object>[]}),
    ]) {
      test('$label is an error, never an empty list', () async {
        final t = _setUp((_) => _json(200, body));
        expect(
          await _errorOf(() => t.source.fetchMembers('10')),
          isA<ServerException>(),
        );
      });
    }

    test('401 -> UnauthorizedException(401)', () async {
      final t = _setUp((_) => _json(401, {'message': 'Unauthenticated.'}));
      final e = await _errorOf(() => t.source.fetchMembers('10'));
      expect((e as UnauthorizedException).statusCode, 401);
    });

    test('403 -> UnauthorizedException(403) with backend message', () async {
      final t = _setUp(
        (_) => _json(403, {'message': 'You are not a member of this family.'}),
      );
      final e = await _errorOf(() => t.source.fetchMembers('10'));
      expect((e as UnauthorizedException).statusCode, 403);
      expect(e.message, 'You are not a member of this family.');
    });

    test('404 HTML error page -> ServerException(404), no crash', () async {
      final t = _setUp((_) => _html(404));
      final e = await _errorOf(() => t.source.fetchMembers('999'));
      expect((e as ServerException).statusCode, 404);
    });

    test('connection failure -> NetworkException', () async {
      final t = _setUp(
        (o) => throw DioException(
          requestOptions: o,
          type: DioExceptionType.connectionError,
        ),
      );
      expect(
        await _errorOf(() => t.source.fetchMembers('10')),
        isA<NetworkException>(),
      );
    });
  });

  group('GET /families', () {
    test('GETs https://eyye24.com/api/v1/families with the Bearer token and '
        'parses a {success, data: [...]} envelope', () async {
      final t = _setUp(
        (_) => _json(200, {
          'success': true,
          'message': 'Families fetched.',
          'data': [
            _family,
            {
              'id': '13',
              'name': 'Beach House',
              'type': 'villa',
              'members_count': '4',
            },
          ],
        }),
      );

      final families = await t.source.fetchFamilies();

      final req = t.adapter.requests.single;
      expect(req.method, 'GET');
      expect(req.uri.toString(), 'https://eyye24.com/api/v1/families');
      expect(req.headers['Authorization'], 'Bearer test-token');
      expect(req.headers['Accept'], 'application/json');

      expect(families.map((f) => f.id), ['12', '13']);
      expect(families.map((f) => f.name), ['Chauhan Family', 'Beach House']);
      expect(families[1].type, GroupType.villa);
      expect(families[1].membersCount, 4);
    });

    for (final (label, body) in <(String, Object)>[
      (
        'data.families',
        {
          'success': true,
          'data': {
            'families': [_family],
          },
        },
      ),
      (
        'a paginator (data.data)',
        {
          'success': true,
          'data': {
            'current_page': 1,
            'data': [_family],
          },
        },
      ),
      ('a bare array', [_family]),
    ]) {
      test('also accepts the list under $label', () async {
        final t = _setUp((_) => _json(200, body));
        final families = await t.source.fetchFamilies();
        expect(families.single.id, '12');
      });
    }

    test('an empty list is a valid, empty result', () async {
      final t = _setUp(
        (_) => _json(200, {'success': true, 'data': <Object>[]}),
      );
      expect(await t.source.fetchFamilies(), isEmpty);
    });

    for (final (label, body) in <(String, Object)>[
      ('no data key', {'success': true}),
      ('data is null', {'success': true, 'data': null}),
      ('data is a string', {'success': true, 'data': 'none'}),
      (
        'data is an object without a list',
        {
          'success': true,
          'data': {'total': 0},
        },
      ),
      (
        'an item is not an object',
        {
          'success': true,
          'data': [_family, 'oops'],
        },
      ),
      (
        'an item has no id',
        {
          'success': true,
          'data': [
            _family,
            {'name': 'No Id'},
          ],
        },
      ),
      ('success is false', {'success': false, 'data': <Object>[]}),
    ]) {
      test('$label is an error, never an empty list', () async {
        final t = _setUp((_) => _json(200, body));
        expect(await _errorOf(t.source.fetchFamilies), isA<ServerException>());
      });
    }

    test('a 200 HTML page is an error, never an empty list', () async {
      final t = _setUp((_) => _html(200));
      expect(await _errorOf(t.source.fetchFamilies), isA<ServerException>());
    });

    test('404 HTML error page -> ServerException(404), no crash', () async {
      final t = _setUp((_) => _html(404));
      final e = await _errorOf(t.source.fetchFamilies);
      expect((e as ServerException).statusCode, 404);
    });

    test('401 -> UnauthorizedException(401)', () async {
      final t = _setUp((_) => _json(401, {'message': 'Unauthenticated.'}));
      final e = await _errorOf(t.source.fetchFamilies);
      expect((e as UnauthorizedException).statusCode, 401);
    });

    test('429 -> ServerException with retry_after', () async {
      final t = _setUp(
        (_) => _json(429, {'message': 'Slow down.', 'retry_after': '12'}),
      );
      final e = await _errorOf(t.source.fetchFamilies);
      expect((e as ServerException).statusCode, 429);
      expect(e.retryAfterSeconds, 12);
    });

    test('connection failure -> NetworkException', () async {
      final t = _setUp(
        (o) => throw DioException(
          requestOptions: o,
          type: DioExceptionType.connectionError,
        ),
      );
      expect(await _errorOf(t.source.fetchFamilies), isA<NetworkException>());
    });
  });
}
