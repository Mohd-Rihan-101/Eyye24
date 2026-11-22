import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/network/interceptors/auth_interceptor.dart';
import 'package:eyye24_app/features/family/data/family_remote_data_source.dart';
import 'package:eyye24_app/features/family/domain/family_invitation.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';

import '../auth/test_doubles.dart';

/// Records every outgoing request (and its body) and answers with [respond].
/// Nothing leaves the process: no real invitation or SMS is ever sent.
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
    var body = '';
    if (requestStream != null) {
      final bytes = await requestStream.expand((chunk) => chunk).toList();
      body = utf8.decode(bytes);
    }
    bodies.add(body);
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

const _invitationJson = {
  'id': 81,
  'family': {'id': 12, 'name': 'Chauhan Family'},
  'invited_by': {'id': 7, 'name': 'Asha'},
  'mobile': '+919876543210',
  'relationship': 'brother',
  'permission': 'view',
  'status': 'pending',
  'expires_at': '2026-10-27T10:00:00.000000Z',
};

Future<SentInvitation> _invite(FamilyRemoteDataSourceImpl source) =>
    source.inviteMember(
      familyId: '12',
      name: 'Rayyan',
      mobile: '+919876543210',
      relationship: FamilyRelationship.brother,
      permission: PermissionLevel.emergencyOnly,
    );

void main() {
  group('POST /families/{id}/invitations', () {
    test('POSTs exactly the documented JSON body once, with the stored '
        'Bearer token', () async {
      final t = _setUp(
        (_) => _json(201, {
          'success': true,
          'message': 'Invitation sent successfully.',
          'data': _invitationJson,
        }),
      );

      final sent = await _invite(t.source);

      expect(t.adapter.requests, hasLength(1));
      final req = t.adapter.requests.single;
      expect(req.method, 'POST');
      expect(
        req.uri.toString(),
        'https://eyye24.com/api/v1/families/12/invitations',
      );
      expect(req.headers['Authorization'], 'Bearer test-token');
      expect(req.headers['Accept'], 'application/json');
      expect(jsonDecode(t.adapter.bodies.single), {
        'name': 'Rayyan',
        'mobile': '+919876543210',
        'relationship': 'brother',
        'permission': 'emergency_only',
      });
      expect(sent.message, 'Invitation sent successfully.');
      expect(sent.invitation?.id, '81');
      expect(sent.invitation?.status, InvitationStatus.pending);
    });

    test('sends the confirmed contract body and parses the confirmed '
        'response', () async {
      final t = _setUp(
        (_) => _json(201, {
          'success': true,
          'message': 'Family invitation sent successfully.',
          'data': {
            'invitation_id': 21,
            'family_id': 10,
            'mobile': '+918171571476',
            'relationship': 'brother',
            'permission': 'view',
            'status': 'pending',
            'expires_at': '2026-11-15T07:55:06.000000Z',
          },
        }),
      );

      final sent = await t.source.inviteMember(
        familyId: '10',
        name: 'Rayyan',
        mobile: '+918171571476',
        relationship: FamilyRelationship.brother,
        permission: PermissionLevel.view,
      );

      final req = t.adapter.requests.single;
      expect(req.method, 'POST');
      expect(
        req.uri.toString(),
        'https://eyye24.com/api/v1/families/10/invitations',
      );
      expect(jsonDecode(t.adapter.bodies.single), {
        'name': 'Rayyan',
        'mobile': '+918171571476',
        'relationship': 'brother',
        'permission': 'view',
      });
      expect(sent.message, 'Family invitation sent successfully.');
      final invitation = sent.invitation!;
      expect(invitation.id, '21');
      expect(invitation.familyId, '10');
      expect(invitation.mobile, '+918171571476');
      expect(invitation.relationship, 'brother');
      expect(invitation.permissionValue, 'view');
      expect(invitation.status, InvitationStatus.pending);
      expect(invitation.expiresAt, DateTime.utc(2026, 11, 15, 7, 55, 6));
    });

    test(
      'a 422 name error is a ValidationException on the name field',
      () async {
        final t = _setUp(
          (_) => _json(422, {
            'success': false,
            'message': 'The name field is required.',
            'errors': {
              'name': ['The name field is required.'],
            },
          }),
        );
        final error = await _errorOf(() => _invite(t.source));
        expect(
          error,
          isA<ValidationException>().having(
            (e) => e.fieldErrors['name'],
            'name errors',
            ['The name field is required.'],
          ),
        );
        expect(t.adapter.requests, hasLength(1));
      },
    );

    test('a 2xx without a readable invitation is still a success', () async {
      for (final body in [
        {'success': true},
        {'success': true, 'data': null},
        {
          'success': true,
          'data': {'no_id': true},
        },
      ]) {
        final t = _setUp((_) => _json(201, body));
        final sent = await _invite(t.source);
        expect(sent.invitation, isNull);
      }
    });

    test('success: false in a 2xx body is an error', () async {
      final t = _setUp(
        (_) => _json(200, {'success': false, 'message': 'Not allowed.'}),
      );
      final error = await _errorOf(() => _invite(t.source));
      expect(error, isA<ServerException>());
      expect((error as ServerException).message, 'Not allowed.');
    });

    test('maps 403, 409, 422 and 500 to typed errors and never '
        'retries', () async {
      final cases = <int, Matcher>{
        403: isA<UnauthorizedException>().having(
          (e) => e.statusCode,
          'statusCode',
          403,
        ),
        409: isA<ServerException>().having(
          (e) => e.statusCode,
          'statusCode',
          409,
        ),
        422: isA<ValidationException>().having(
          (e) => e.fieldErrors['mobile'],
          'mobile errors',
          ['The mobile format is invalid.'],
        ),
        500: isA<ServerException>().having(
          (e) => e.statusCode,
          'statusCode',
          500,
        ),
      };
      for (final MapEntry(key: status, value: matcher) in cases.entries) {
        final t = _setUp(
          (_) => _json(status, {
            'success': false,
            'message': 'Error $status',
            if (status == 422)
              'errors': {
                'mobile': ['The mobile format is invalid.'],
              },
          }),
        );
        final error = await _errorOf(() => _invite(t.source));
        expect(error, matcher, reason: 'HTTP $status');
        expect(t.adapter.requests, hasLength(1), reason: 'HTTP $status');
      }
    });

    test('a connection error is not retried (the POST may have been '
        'processed)', () async {
      var calls = 0;
      final t = _setUp((options) {
        calls++;
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        );
      });
      final error = await _errorOf(() => _invite(t.source));
      expect(error, isA<NetworkException>());
      expect(calls, 1);
    });
  });

  group('GET /family-invitations', () {
    test('GETs the documented path with the token and parses each '
        'invitation', () async {
      final t = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': [_invitationJson],
        }),
      );

      final list = await t.source.fetchMyInvitations();

      final req = t.adapter.requests.single;
      expect(req.method, 'GET');
      expect(
        req.uri.toString(),
        'https://eyye24.com/api/v1/family-invitations',
      );
      expect(req.headers['Authorization'], 'Bearer test-token');
      final invitation = list.single;
      expect(invitation.id, '81');
      expect(invitation.familyId, '12');
      expect(invitation.familyName, 'Chauhan Family');
      expect(invitation.inviterName, 'Asha');
      expect(invitation.relationshipLabel, 'Brother');
      expect(invitation.permissionLabel, 'View');
      expect(invitation.status, InvitationStatus.pending);
      expect(invitation.expiresAt, DateTime.utc(2026, 10, 27, 10));
    });

    test(
      'accepts the list nested as data.invitations or a paginator',
      () async {
        for (final data in [
          {
            'invitations': [_invitationJson],
          },
          {
            'data': [_invitationJson],
            'current_page': 1,
          },
        ]) {
          final t = _setUp((_) => _json(200, {'success': true, 'data': data}));
          expect((await t.source.fetchMyInvitations()).single.id, '81');
        }
      },
    );

    test('an empty list is empty; an unreadable body or item is an error, '
        'never an empty list', () async {
      final empty = _setUp((_) => _json(200, {'success': true, 'data': []}));
      expect(await empty.source.fetchMyInvitations(), isEmpty);

      for (final body in <Object>[
        {'success': true, 'data': 'nope'},
        {
          'success': true,
          'data': [
            {'family_id': 12},
          ],
        },
        'plain text',
      ]) {
        final t = _setUp((_) => _json(200, body));
        expect(
          await _errorOf(t.source.fetchMyInvitations),
          isA<ServerException>(),
        );
      }
    });

    test('401 is an UnauthorizedException', () async {
      final t = _setUp(
        (_) => _json(401, {'success': false, 'message': 'Unauthenticated.'}),
      );
      final error = await _errorOf(t.source.fetchMyInvitations);
      expect(
        error,
        isA<UnauthorizedException>().having((e) => e.statusCode, 'code', 401),
      );
    });
  });

  group('accept / reject', () {
    test('POST the documented paths with no body and return the backend '
        'message', () async {
      final t = _setUp(
        (_) => _json(200, {'success': true, 'message': 'Done.'}),
      );

      expect(await t.source.acceptInvitation('81'), 'Done.');
      expect(await t.source.rejectInvitation('82'), 'Done.');

      expect(t.adapter.requests.map((r) => r.method), ['POST', 'POST']);
      expect(t.adapter.requests.map((r) => r.uri.toString()), [
        'https://eyye24.com/api/v1/family-invitations/81/accept',
        'https://eyye24.com/api/v1/family-invitations/82/reject',
      ]);
      expect(t.adapter.bodies, ['', '']);
      expect(
        t.adapter.requests.map((r) => r.headers['Authorization']),
        everyElement('Bearer test-token'),
      );
    });

    test('an id is path-encoded, never interpreted as a path', () async {
      final t = _setUp((_) => _json(200, {'success': true}));
      await t.source.acceptInvitation('8/../1');
      expect(
        t.adapter.requests.single.uri.path,
        '/api/v1/family-invitations/8%2F..%2F1/accept',
      );
    });

    test('409 and 410 keep their status codes', () async {
      for (final status in [404, 409, 410]) {
        final t = _setUp(
          (_) => _json(status, {'success': false, 'message': 'No.'}),
        );
        final error = await _errorOf(() => t.source.acceptInvitation('81'));
        expect(
          error,
          isA<ServerException>().having((e) => e.statusCode, 'code', status),
        );
        expect(t.adapter.requests, hasLength(1));
      }
    });
  });

  group('GET /families/{id}', () {
    test(
      'GETs the documented path and parses the family, flat or nested',
      () async {
        for (final data in [
          {'id': 12, 'name': 'Chauhan Family', 'type': 'home'},
          {
            'family': {'id': 12, 'name': 'Chauhan Family', 'type': 'home'},
          },
        ]) {
          final t = _setUp((_) => _json(200, {'success': true, 'data': data}));
          final family = await t.source.fetchFamily('12');
          expect(
            t.adapter.requests.single.uri.toString(),
            'https://eyye24.com/api/v1/families/12',
          );
          expect(family.id, '12');
          expect(family.name, 'Chauhan Family');
        }
      },
    );

    test('an unreadable family is an error', () async {
      final t = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {'name': 'No id'},
        }),
      );
      expect(
        await _errorOf(() => t.source.fetchFamily('12')),
        isA<ServerException>(),
      );
    });
  });
}
