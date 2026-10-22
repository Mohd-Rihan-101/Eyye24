// Fake-HTTP tests for the Family management and Join Code endpoints
// (FAMILY-SAFE-CIRCLE-API-ENDPOINTS.txt APIs 4 and 10-21). No request leaves
// the process: a recording adapter answers every call.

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
import 'package:eyye24_app/features/family/domain/family_invitation.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';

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

ResponseBody _html(int status) => ResponseBody.fromString(
  '<!DOCTYPE html><html><body>Server Error</body></html>',
  status,
  headers: {
    Headers.contentTypeHeader: ['text/html; charset=UTF-8'],
  },
);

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

const _base = 'https://eyye24.com/api/v1';

Future<Object?> _errorOf(Future<Object?> Function() call) async {
  try {
    await call();
    return null;
  } catch (e) {
    return e;
  }
}

/// One request: method, absolute URL, auth headers, JSON body (or none).
void _expectRequest(
  _RecordingAdapter adapter,
  String method,
  String path, {
  Map<String, Object?>? body,
}) {
  expect(adapter.requests, hasLength(1));
  final req = adapter.requests.single;
  expect(req.method, method);
  expect(req.uri.toString(), '$_base$path');
  expect(req.headers['Authorization'], 'Bearer test-token');
  expect(req.headers['Accept'], 'application/json');
  if (body == null) {
    expect(adapter.bodies.single, isEmpty);
  } else {
    expect(jsonDecode(adapter.bodies.single), body);
  }
}

void main() {
  group('API 4 — PATCH /families/{id}', () {
    test('sends only the fields given and parses the returned family', () async {
      final t = _setUp(
        (_) => _json(200, {
          'success': true,
          'message': 'Family updated.',
          'data': {'id': 12, 'name': 'My Family', 'type': 'villa'},
        }),
      );

      final family = await t.source.updateFamily(
        familyId: '12',
        name: 'My Family',
        type: GroupType.villa,
      );

      _expectRequest(
        t.adapter,
        'PATCH',
        '/families/12',
        body: {'name': 'My Family', 'type': 'villa'},
      );
      expect(family?.name, 'My Family');
      expect(family?.type, GroupType.villa);
    });

    test('omits a field that is not changing', () async {
      final t = _setUp((_) => _json(200, {'success': true}));

      final family = await t.source.updateFamily(
        familyId: '12',
        type: GroupType.mansion,
      );

      _expectRequest(
        t.adapter,
        'PATCH',
        '/families/12',
        body: {'type': 'mansion'},
      );
      // No family in the body: still a confirmed update.
      expect(family, isNull);
    });

    test('403 and 422 surface as typed errors with field messages', () async {
      final forbidden = _setUp(
        (_) => _json(403, {'success': false, 'message': 'Forbidden.'}),
      );
      final e403 = await _errorOf(
        () => forbidden.source.updateFamily(familyId: '12', name: 'X'),
      );
      expect(e403, isA<UnauthorizedException>());
      expect((e403! as UnauthorizedException).statusCode, 403);

      final invalid = _setUp(
        (_) => _json(422, {
          'message': 'The type is invalid.',
          'errors': {
            'type': ['The selected type is invalid.'],
          },
        }),
      );
      final e422 = await _errorOf(
        () => invalid.source.updateFamily(familyId: '12', type: GroupType.home),
      );
      expect(e422, isA<ValidationException>());
      expect((e422! as ValidationException).fieldErrors['type'], [
        'The selected type is invalid.',
      ]);
    });
  });

  group('APIs 10-13 — members, leave, ownership', () {
    test('API 10: PATCH /families/{id}/members/{member_id} {permission}', () async {
      final t = _setUp(
        (_) => _json(200, {'success': true, 'message': 'Permission updated.'}),
      );

      final message = await t.source.updateMemberPermission(
        familyId: '12',
        memberId: '42',
        permission: PermissionLevel.emergencyOnly,
      );

      _expectRequest(
        t.adapter,
        'PATCH',
        '/families/12/members/42',
        body: {'permission': 'emergency_only'},
      );
      expect(message, 'Permission updated.');
    });

    test('API 11: DELETE /families/{id}/members/{member_id}, no body', () async {
      final t = _setUp((_) => _json(200, {'success': true}));

      final message = await t.source.removeMember(
        familyId: '12',
        memberId: '42',
      );

      _expectRequest(t.adapter, 'DELETE', '/families/12/members/42');
      expect(message, isNull);
    });

    test('API 12: POST /families/{id}/leave, no body; an empty 204 is a '
        'success', () async {
      final t = _setUp((_) => ResponseBody.fromString('', 204));

      await t.source.leaveFamily('12');

      _expectRequest(t.adapter, 'POST', '/families/12/leave');
    });

    test('API 13: POST /families/{id}/transfer-ownership sends member_id as '
        'the documented number', () async {
      final t = _setUp((_) => _json(200, {'success': true}));

      await t.source.transferOwnership(familyId: '12', memberId: '42');

      _expectRequest(
        t.adapter,
        'POST',
        '/families/12/transfer-ownership',
        body: {'member_id': 42},
      );
    });

    test('a 2xx with success:false is still an error', () async {
      final t = _setUp(
        (_) => _json(200, {
          'success': false,
          'message': 'Owner cannot leave the family.',
        }),
      );

      final error = await _errorOf(() => t.source.leaveFamily('12'));

      expect(error, isA<ServerException>());
      expect('$error', 'Owner cannot leave the family.');
    });

    test('409 and 404 keep their status; an HTML 500 is a server error', () async {
      final conflict = _setUp(
        (_) => _json(409, {'success': false, 'message': 'Already removed.'}),
      );
      final e409 = await _errorOf(
        () => conflict.source.removeMember(familyId: '12', memberId: '42'),
      );
      expect((e409! as ServerException).statusCode, 409);

      final missing = _setUp((_) => _json(404, {'message': 'Not found.'}));
      final e404 = await _errorOf(
        () => missing.source.transferOwnership(familyId: '12', memberId: '9'),
      );
      expect((e404! as ServerException).statusCode, 404);

      final broken = _setUp((_) => _html(500));
      final e500 = await _errorOf(() => broken.source.leaveFamily('12'));
      expect((e500! as ServerException).statusCode, 500);
    });

    test('IDs are path-encoded', () async {
      final t = _setUp((_) => _json(200, {'success': true}));

      await t.source.removeMember(familyId: '1 2', memberId: 'a/b');

      expect(
        t.adapter.requests.single.uri.toString(),
        '$_base/families/1%202/members/a%2Fb',
      );
    });
  });

  group('APIs 14-15 — joining with a Join Code', () {
    test('API 14: POST /families/join-code/validate returns the family preview '
        'and joins nothing', () async {
      final t = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {
            'family': {
              'id': 12,
              'name': 'Chauhan Family',
              'type': 'home',
              'members_count': 3,
            },
          },
        }),
      );

      final preview = await t.source.validateJoinCode('EY8KD72P');

      _expectRequest(
        t.adapter,
        'POST',
        '/families/join-code/validate',
        body: {'join_code': 'EY8KD72P'},
      );
      expect(preview.familyName, 'Chauhan Family');
      expect(preview.familyId, '12');
      expect(preview.typeLabel, 'Home');
      expect(preview.membersCount, 3);
    });

    test('API 14: an invalid code is a 404; a preview without a name is '
        'unreadable', () async {
      final invalid = _setUp(
        (_) => _json(404, {'success': false, 'message': 'Invalid join code.'}),
      );
      final e404 = await _errorOf(
        () => invalid.source.validateJoinCode('BAD'),
      );
      expect((e404! as ServerException).statusCode, 404);
      expect('$e404', 'Invalid join code.');

      final nameless = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {'id': 12},
        }),
      );
      final unreadable = await _errorOf(
        () => nameless.source.validateJoinCode('EY8KD72P'),
      );
      expect('$unreadable', 'The server returned an unexpected response.');
    });

    test('API 15: POST /families/join {join_code, relationship}', () async {
      final t = _setUp(
        (_) => _json(201, {
          'success': true,
          'message': 'Join request submitted.',
        }),
      );

      final message = await t.source.joinFamily(
        joinCode: 'EY8KD72P',
        relationship: FamilyRelationship.brother,
      );

      _expectRequest(
        t.adapter,
        'POST',
        '/families/join',
        body: {'join_code': 'EY8KD72P', 'relationship': 'brother'},
      );
      expect(message, 'Join request submitted.');
    });

    test('API 15: a 5xx is a ServerException with its status, sent exactly '
        'once (a POST is never retried)', () async {
      final t = _setUp((_) => _json(500, {'message': 'Server Error'}));

      final error = await _errorOf(
        () => t.source.joinFamily(
          joinCode: 'EY8KD72P',
          relationship: FamilyRelationship.son,
        ),
      );

      expect(error, isA<ServerException>());
      expect((error! as ServerException).statusCode, 500);
      expect(t.adapter.requests, hasLength(1));
      expect(jsonDecode(t.adapter.bodies.single), {
        'join_code': 'EY8KD72P',
        'relationship': 'son',
      });
    });
  });

  group('APIs 16-18 — join requests', () {
    test('API 16: GET /families/{id}/join-requests parses pending members', () async {
      final t = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': [
            {
              'member_id': 58,
              'user': {'id': 70, 'name': 'Asha', 'mobile': '+919811112222'},
              'relationship': 'sister',
              'status': 'pending',
            },
            // Undocumented shape: only `id`.
            {
              'id': 59,
              'user': {'id': 71, 'name': 'Ravi'},
              'status': 'pending',
            },
          ],
        }),
      );

      final requests = await t.source.fetchJoinRequests('12');

      _expectRequest(t.adapter, 'GET', '/families/12/join-requests');
      expect(requests.map((r) => r.id), ['58', '59']);
      expect(requests.first.displayName, 'Asha');
      expect(requests.first.relationshipLabel, 'Sister');
      expect(requests.first.status, 'pending');
    });

    test('API 16: an empty list is empty; an unreadable body is an error, '
        'never an empty list', () async {
      final empty = _setUp((_) => _json(200, {'success': true, 'data': []}));
      expect(await empty.source.fetchJoinRequests('12'), isEmpty);

      final garbled = _setUp(
        (_) => _json(200, {'success': true, 'data': 'nope'}),
      );
      final error = await _errorOf(() => garbled.source.fetchJoinRequests('12'));
      expect('$error', 'The server returned an unexpected response.');

      final idless = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': [
            {'user': {'name': 'No id'}},
          ],
        }),
      );
      expect(
        await _errorOf(() => idless.source.fetchJoinRequests('12')),
        isA<ServerException>(),
      );
    });

    test('APIs 17/18: approve and reject POST with no body', () async {
      final approve = _setUp((_) => _json(200, {'success': true}));
      await approve.source.approveJoinRequest(familyId: '12', memberId: '58');
      _expectRequest(
        approve.adapter,
        'POST',
        '/families/12/join-requests/58/approve',
      );

      final reject = _setUp((_) => _json(200, {'success': true}));
      await reject.source.rejectJoinRequest(familyId: '12', memberId: '58');
      _expectRequest(
        reject.adapter,
        'POST',
        '/families/12/join-requests/58/reject',
      );
    });

    test('API 17: 409 already handled keeps its status', () async {
      final t = _setUp(
        (_) => _json(409, {'success': false, 'message': 'Already processed.'}),
      );
      final error = await _errorOf(
        () => t.source.approveJoinRequest(familyId: '12', memberId: '58'),
      );
      expect((error! as ServerException).statusCode, 409);
    });
  });

  group('APIs 19-21 — Join Code', () {
    test('API 19: GET /families/{id}/join-code', () async {
      final t = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {'join_code': 'EY8KD72P', 'join_code_enabled': true},
        }),
      );

      final code = await t.source.fetchJoinCode('12');

      _expectRequest(t.adapter, 'GET', '/families/12/join-code');
      expect(code.code, 'EY8KD72P');
      expect(code.enabled, isTrue);
    });

    test('API 19: also accepts `code` / `enabled`; nothing usable is an '
        'error', () async {
      final alt = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {'code': 'AB12CD', 'enabled': 0},
        }),
      );
      final code = await alt.source.fetchJoinCode('12');
      expect(code.code, 'AB12CD');
      expect(code.enabled, isFalse);

      final empty = _setUp(
        (_) => _json(200, {'success': true, 'data': <String, Object>{}}),
      );
      expect(
        await _errorOf(() => empty.source.fetchJoinCode('12')),
        isA<ServerException>(),
      );
    });

    test('API 20: POST /families/{id}/join-code/regenerate returns the new '
        'code when sent', () async {
      final t = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {'join_code': 'NEW99XYZ', 'join_code_enabled': true},
        }),
      );

      final code = await t.source.regenerateJoinCode('12');

      _expectRequest(t.adapter, 'POST', '/families/12/join-code/regenerate');
      expect(code?.code, 'NEW99XYZ');
    });

    test('API 20: a 2xx with no code is still confirmed (null)', () async {
      final t = _setUp((_) => _json(200, {'success': true}));
      expect(await t.source.regenerateJoinCode('12'), isNull);
    });

    test('API 21: PATCH /families/{id}/join-code {enabled}', () async {
      final t = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {'join_code': 'EY8KD72P', 'join_code_enabled': false},
        }),
      );

      final code = await t.source.setJoinCodeEnabled(
        familyId: '12',
        enabled: false,
      );

      _expectRequest(
        t.adapter,
        'PATCH',
        '/families/12/join-code',
        body: {'enabled': false},
      );
      expect(code?.enabled, isFalse);
    });

    test('API 21: 403 for a non-admin keeps its status', () async {
      final t = _setUp((_) => _json(403, {'message': 'Forbidden.'}));
      final error = await _errorOf(
        () => t.source.setJoinCodeEnabled(familyId: '12', enabled: true),
      );
      expect((error! as UnauthorizedException).statusCode, 403);
    });
  });
}
