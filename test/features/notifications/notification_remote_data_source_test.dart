import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/network/api_client.dart';
import 'package:eyye24_app/core/network/interceptors/auth_interceptor.dart';
import 'package:eyye24_app/features/notifications/data/notification_history_remote_data_source.dart';
import 'package:eyye24_app/features/notifications/domain/app_notification.dart';
import 'package:eyye24_app/features/notifications/domain/notification_payload.dart';

import '../auth/test_doubles.dart';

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

ResponseBody _json(
  int status,
  Object body, {
  Map<String, List<String>>? headers,
}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
    ...?headers,
  },
);

ResponseBody _html(int status) => ResponseBody.fromString(
  '<!DOCTYPE html><html><body><h1>Server Error</h1></body></html>',
  status,
  headers: {
    Headers.contentTypeHeader: ['text/html; charset=UTF-8'],
  },
);

// Exactly the documented examples (FCM-apis.txt / API_EXAMPLES-FCM.txt).
const _listBody = {
  'success': true,
  'data': [
    {
      'id': 101,
      'type': 'family_invitation',
      'title': 'Family Invitation',
      'body': 'You have been invited to a Safe Circle.',
      'data': {'family_id': 12, 'invitation_id': 45},
      'read_at': null,
      'created_at': '2026-10-18T10:00:00Z',
    },
  ],
  'meta': {'current_page': 1, 'per_page': 20, 'total': 1, 'last_page': 1},
};

const _prefs = {
  'family_invitation': true,
  'join_request': true,
  'safety_reminder': false,
  'subscription_reminder': true,
};

({NotificationRemoteDataSourceImpl source, _RecordingAdapter adapter}) _setUp(
  ResponseBody Function(RequestOptions) respond, {
  String? token = 'test-token',
}) {
  final local = FakeAuthLocalStorage()
    ..token = token
    ..tokenType = 'Bearer';
  final adapter = _RecordingAdapter(respond);
  final dio = Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl))
    ..httpClientAdapter = adapter
    ..interceptors.add(AuthInterceptor(local));
  return (
    source: NotificationRemoteDataSourceImpl(ApiClient(dio: dio)),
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
  group('GET /notifications', () {
    test('sends the Bearer token and the documented query, and parses the '
        'documented page', () async {
      final s = _setUp((_) => _json(200, _listBody));

      final page = await s.source.fetchPage(
        page: 2,
        perPage: 20,
        unreadOnly: true,
      );

      final request = s.adapter.requests.single;
      expect(request.method, 'GET');
      expect(
        request.uri.toString(),
        startsWith('https://eyye24.com/api/v1/notifications?'),
      );
      expect(request.uri.queryParameters, {
        'per_page': '20',
        'page': '2',
        'unread_only': '1',
      });
      expect(request.headers['Authorization'], 'Bearer test-token');
      expect(request.headers['Accept'], 'application/json');

      expect(page.currentPage, 1);
      expect(page.perPage, 20);
      expect(page.total, 1);
      expect(page.lastPage, 1);
      expect(page.hasMore, isFalse);
      final item = page.items.single;
      expect(item.id, '101');
      expect(item.category, AppNotificationCategory.familyInvitation);
      expect(item.title, 'Family Invitation');
      expect(item.message, 'You have been invited to a Safe Circle.');
      expect(item.isRead, isFalse);
      expect(item.receivedAt, DateTime.utc(2026, 10, 18, 10));
      expect(item.payload?.type, NotificationType.familyInvitation);
      expect(item.payload?.data['invitation_id'], '45');
    });

    test('per_page is capped at 100 and unread_only defaults to 0', () async {
      final s = _setUp((_) => _json(200, _listBody));
      await s.source.fetchPage(perPage: 500);

      expect(s.adapter.requests.single.uri.queryParameters, {
        'per_page': '100',
        'page': '1',
        'unread_only': '0',
      });
    });

    test('hasMore follows meta.last_page', () async {
      final s = _setUp(
        (_) => _json(200, {
          ..._listBody,
          'meta': {
            'current_page': 1,
            'per_page': 20,
            'total': 45,
            'last_page': 3,
          },
        }),
      );
      expect((await s.source.fetchPage()).hasMore, isTrue);
    });

    test('a missing meta block or malformed item is an error, never a '
        'partial list', () async {
      for (final body in [
        {'success': true, 'data': _listBody['data']},
        {
          ..._listBody,
          'data': [
            {'id': 1, 'type': 'x', 'title': 't', 'body': 'b', 'read_at': null},
          ],
        },
        {
          ..._listBody,
          'data': {'not': 'a list'},
        },
      ]) {
        final s = _setUp((_) => _json(200, body));
        expect(
          await _errorOf(s.source.fetchPage),
          isA<ServerException>(),
          reason: '$body',
        );
      }
    });

    test('an HTML error page is a ServerException', () async {
      final s = _setUp((_) => _html(500));
      final error = await _errorOf(s.source.fetchPage);
      expect(error, isA<ServerException>());
      expect((error as ServerException).statusCode, 500);
    });

    test('success:false surfaces the backend message', () async {
      final s = _setUp(
        (_) => _json(200, {'success': false, 'message': 'Nope'}),
      );
      final error = await _errorOf(s.source.fetchPage);
      expect(error.toString(), 'Nope');
    });
  });

  group('parseServerNotification', () {
    Map<String, dynamic> item([Map<String, dynamic> overrides = const {}]) => {
      'id': 101,
      'type': 'family_invitation',
      'title': 'Family Invitation',
      'body': 'Body',
      'read_at': null,
      'created_at': '2026-10-18T10:00:00Z',
      ...overrides,
    };

    test('data is optional (API_EXAMPLES-FCM.txt omits it)', () {
      final parsed = parseServerNotification(item());
      expect(parsed.payload?.type, NotificationType.familyInvitation);
    });

    test('read_at set = read', () {
      expect(
        parseServerNotification(
          item({'read_at': '2026-10-18T10:10:00Z'}),
        ).isRead,
        isTrue,
      );
    });

    test('"sos" (the backend\'s SOS type) is an emergency alert, keeping '
        'its sos_id/family_id', () {
      final parsed = parseServerNotification(
        item({
          'type': 'sos',
          'data': {'sos_id': '501', 'family_id': '12'},
        }),
      );
      expect(parsed.category, AppNotificationCategory.sosAlert);
      expect(parsed.payload?.type, NotificationType.sosAlert);
      expect(parsed.payload?.rawType, 'sos');
      expect(parsed.payload?.data['sos_id'], '501');
    });

    test('the legacy "sos_alert" is still an emergency alert; other types '
        'are unchanged', () {
      expect(
        parseServerNotification(item({'type': 'sos_alert'})).category,
        AppNotificationCategory.sosAlert,
      );
      expect(
        parseServerNotification(item({'type': 'family_invitation'})).category,
        AppNotificationCategory.familyInvitation,
      );
      expect(
        parseServerNotification(item({'type': 'join_approved'})).category,
        AppNotificationCategory.general,
      );
    });

    test('SOS updates get their own, non-urgent category and keep their '
        'ids', () {
      for (final (type, category) in [
        ('sos_resolved', AppNotificationCategory.sosResolved),
        ('sos_acknowledged', AppNotificationCategory.sosAcknowledged),
      ]) {
        final parsed = parseServerNotification(
          item({
            'type': type,
            'data': {'sos_id': '501', 'family_id': '12'},
          }),
        );
        expect(parsed.category, category);
        expect(parsed.category.label, 'SOS update');
        expect(parsed.category.isUrgent, isFalse);
        expect(parsed.payload?.data['sos_id'], '501');
        expect(parsed.payload?.data['family_id'], '12');
      }
    });

    test('a data.type cannot override the item type', () {
      final parsed = parseServerNotification(
        item({
          'data': {'type': 'sos_alert'},
        }),
      );
      expect(parsed.payload?.type, NotificationType.familyInvitation);
    });

    test('missing or wrongly typed required fields throw FormatException', () {
      for (final overrides in <Map<String, dynamic>>[
        {'id': null},
        {'id': ''},
        {'type': 3},
        {'title': null},
        {'body': null},
        {'created_at': null},
        {'created_at': 'yesterday'},
        {'read_at': 'not a date'},
        {'data': 'string'},
      ]) {
        expect(
          () => parseServerNotification(item(overrides)),
          throwsFormatException,
          reason: '$overrides',
        );
      }
    });
  });

  group('GET /notifications/unread-count', () {
    test('parses data.unread_count', () async {
      final s = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {'unread_count': 3},
        }),
      );
      expect(await s.source.fetchUnreadCount(), 3);
      expect(
        s.adapter.requests.single.uri.toString(),
        'https://eyye24.com/api/v1/notifications/unread-count',
      );
    });

    test('a non-integer count is an error', () async {
      final s = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {'unread_count': '3'},
        }),
      );
      expect(await _errorOf(s.source.fetchUnreadCount), isA<ServerException>());
    });
  });

  group('PATCH /notifications/{id}/read', () {
    test('uses PATCH with no body and returns read_at', () async {
      final s = _setUp(
        (_) => _json(200, {
          'success': true,
          'message': 'Notification marked as read.',
          'data': {'id': 101, 'read_at': '2026-10-18T10:10:00Z'},
        }),
      );

      final readAt = await s.source.markRead('101');

      final request = s.adapter.requests.single;
      expect(request.method, 'PATCH');
      expect(
        request.uri.toString(),
        'https://eyye24.com/api/v1/notifications/101/read',
      );
      expect(request.headers['Authorization'], 'Bearer test-token');
      expect(readAt, DateTime.utc(2026, 10, 18, 10, 10));
    });

    test('the id is path-encoded', () async {
      final s = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {'read_at': '2026-10-18T10:10:00Z'},
        }),
      );
      await s.source.markRead('a/b');
      expect(
        s.adapter.requests.single.uri.path,
        '/api/v1/notifications/a%2Fb/read',
      );
    });

    test(
      '404 (not this user\'s notification) is a ServerException 404',
      () async {
        final s = _setUp((_) => _json(404, {'message': 'Not found.'}));
        final error = await _errorOf(() => s.source.markRead('101'));
        expect(error, isA<ServerException>());
        expect((error as ServerException).statusCode, 404);
      },
    );
  });

  group('POST /notifications/read-all', () {
    test('POSTs {} and returns updated_count', () async {
      final s = _setUp(
        (_) => _json(200, {
          'success': true,
          'message': 'All notifications marked as read.',
          'data': {'updated_count': 3},
        }),
      );
      expect(await s.source.markAllRead(), 3);
      expect(s.adapter.requests.single.method, 'POST');
      expect(s.adapter.body, '{}');
    });
  });

  group('notification preferences', () {
    test(
      'GET parses the documented keys as-is (no mapping to local keys)',
      () async {
        final s = _setUp((_) => _json(200, {'success': true, 'data': _prefs}));
        final prefs = await s.source.fetchPreferences();
        expect(prefs.values, _prefs);
        expect(s.adapter.requests.single.method, 'GET');
      },
    );

    test(
      'PATCH sends {"preferences": {...}} and returns the server\'s set',
      () async {
        final s = _setUp(
          (_) => _json(200, {
            'success': true,
            'message': 'Notification preferences updated.',
            'data': _prefs,
          }),
        );
        final prefs = await s.source.updatePreferences({
          'safety_reminder': false,
        });

        final request = s.adapter.requests.single;
        expect(request.method, 'PATCH');
        expect(
          request.uri.toString(),
          'https://eyye24.com/api/v1/notifications/preferences',
        );
        expect(jsonDecode(s.adapter.body), {
          'preferences': {'safety_reminder': false},
        });
        expect(prefs.values['safety_reminder'], isFalse);
      },
    );

    test('a non-boolean value is an error', () async {
      final s = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {'family_invitation': 'yes'},
        }),
      );
      expect(await _errorOf(s.source.fetchPreferences), isA<ServerException>());
    });

    test('422 carries the field errors', () async {
      final s = _setUp(
        (_) => _json(422, {
          'message': 'The given data was invalid.',
          'errors': {
            'preferences.sos': ['This preference cannot be changed.'],
          },
        }),
      );
      final error = await _errorOf(
        () => s.source.updatePreferences({'sos': false}),
      );
      expect(error, isA<ValidationException>());
      expect((error as ValidationException).fieldErrors.keys, [
        'preferences.sos',
      ]);
    });
  });

  group('POST /notifications/{id}/acknowledge', () {
    test('POSTs {} and requires acknowledged: true', () async {
      final s = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {'notification_id': 101, 'acknowledged': true},
        }),
      );
      await s.source.acknowledge('101');
      expect(
        s.adapter.requests.single.uri.toString(),
        'https://eyye24.com/api/v1/notifications/101/acknowledge',
      );
      expect(s.adapter.body, '{}');
    });

    test('acknowledged: false is an error', () async {
      final s = _setUp(
        (_) => _json(200, {
          'success': true,
          'data': {'notification_id': 101, 'acknowledged': false},
        }),
      );
      expect(
        await _errorOf(() => s.source.acknowledge('101')),
        isA<ServerException>(),
      );
    });

    test('409 (already acknowledged) is a ServerException 409', () async {
      final s = _setUp((_) => _json(409, {'message': 'Already acknowledged.'}));
      final error = await _errorOf(() => s.source.acknowledge('101'));
      expect((error as ServerException).statusCode, 409);
      expect(error.message, 'Already acknowledged.');
    });
  });

  group('HTTP errors (every endpoint goes through the same mapping)', () {
    test('401 and 403 are UnauthorizedException with their status', () async {
      for (final status in [401, 403]) {
        final s = _setUp((_) => _json(status, {'message': 'Unauthenticated.'}));
        final error = await _errorOf(s.source.fetchUnreadCount);
        expect(error, isA<UnauthorizedException>());
        expect((error as UnauthorizedException).statusCode, status);
      }
    });

    test('429 carries Retry-After', () async {
      final s = _setUp(
        (_) => _json(
          429,
          {'message': 'Too Many Attempts.'},
          headers: {
            'retry-after': ['30'],
          },
        ),
      );
      final error = await _errorOf(s.source.fetchPage);
      expect((error as ServerException).statusCode, 429);
      expect(error.retryAfterSeconds, 30);
    });

    test(
      'without a stored token no Authorization header is invented',
      () async {
        final s = _setUp(
          (_) => _json(401, {'message': 'Unauthenticated.'}),
          token: null,
        );
        await _errorOf(s.source.fetchUnreadCount);
        expect(
          s.adapter.requests.single.headers.containsKey('Authorization'),
          isFalse,
        );
      },
    );
  });
}
