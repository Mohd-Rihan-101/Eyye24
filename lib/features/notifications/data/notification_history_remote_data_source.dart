import 'package:dio/dio.dart';

import '../../../core/error/exceptions.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../domain/app_notification.dart';
import '../domain/notification_page.dart';
import '../domain/notification_payload.dart';

/// The signed-in user's notification inbox on the Laravel backend
/// (FCM-apis.txt APIs 4-7).
///
/// PROPOSED contract: the routes exist on the server, but the backend has
/// not confirmed they are implemented and tested, so
/// `notificationHistoryRemoteDataSourceProvider` is null unless the app is
/// built with `EYYE24_NOTIFICATION_INBOX_API=true`; the Notification Center
/// and Home badge use it then. [NotificationRemoteDataSourceImpl] follows
/// the documented responses exactly.
///
/// Every call throws the usual `AppException`s on failure.
abstract class NotificationHistoryRemoteDataSource {
  /// `GET /notifications?per_page=&page=&unread_only=`.
  Future<NotificationPage> fetchPage({
    int page = 1,
    int perPage = 20,
    bool unreadOnly = false,
  });

  /// `GET /notifications/unread-count`.
  Future<int> fetchUnreadCount();

  /// `PATCH /notifications/{id}/read`. Returns the server's `read_at`.
  Future<DateTime> markRead(String id);

  /// `POST /notifications/read-all`. Returns `updated_count`.
  Future<int> markAllRead();
}

/// `GET/PATCH /notifications/preferences` (APIs 8 and 13) — proposed
/// contract. Used by Settings → Notifications when the app is built with
/// `EYYE24_NOTIFICATION_PREFERENCES_API=true`, for the categories mapped
/// through `NotificationPreference.serverKey`.
abstract class NotificationPreferencesRemoteDataSource {
  Future<ServerNotificationPreferences> fetchPreferences();

  /// Sends only [changes]; returns the full set the server now holds.
  Future<ServerNotificationPreferences> updatePreferences(
    Map<String, bool> changes,
  );
}

/// `POST /notifications/{id}/acknowledge` (API 9) — proposed contract. Not
/// used by any screen yet (SOS is out of scope).
abstract class NotificationAcknowledgeRemoteDataSource {
  Future<void> acknowledge(String id);
}

class NotificationRemoteDataSourceImpl
    implements
        NotificationHistoryRemoteDataSource,
        NotificationPreferencesRemoteDataSource,
        NotificationAcknowledgeRemoteDataSource {
  NotificationRemoteDataSourceImpl(this._client);

  /// The shared authenticated client — its `AuthInterceptor` attaches the
  /// bearer token, so nothing here touches the token.
  final ApiClient _client;

  static final _json = Options(headers: {'Accept': 'application/json'});

  /// The backend caps `per_page` at 100.
  static const int maxPerPage = 100;

  @override
  Future<NotificationPage> fetchPage({
    int page = 1,
    int perPage = 20,
    bool unreadOnly = false,
  }) async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.notifications,
      queryParameters: {
        'per_page': perPage.clamp(1, maxPerPage),
        'page': page < 1 ? 1 : page,
        'unread_only': unreadOnly ? 1 : 0,
      },
      options: _json,
    );
    final body = _envelope(response.data);
    final data = body['data'];
    final meta = body['meta'];
    if (data is! List || meta is! Map) throw _unexpected();
    try {
      return NotificationPage(
        items: [
          for (final item in data)
            parseServerNotification((item as Map).cast<String, dynamic>()),
        ],
        currentPage: _int(meta['current_page']),
        perPage: _int(meta['per_page']),
        total: _int(meta['total']),
        lastPage: _int(meta['last_page']),
      );
    } catch (_) {
      // A malformed item or meta: report it rather than render a partial or
      // made-up list.
      throw _unexpected();
    }
  }

  @override
  Future<int> fetchUnreadCount() async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.notificationsUnreadCount,
      options: _json,
    );
    final data = _data(response.data);
    try {
      return _int(data['unread_count']);
    } on FormatException {
      throw _unexpected();
    }
  }

  @override
  Future<DateTime> markRead(String id) async {
    final response = await _client.patch<dynamic>(
      ApiEndpoints.notificationRead(id),
      options: _json,
    );
    final readAt = _data(response.data)['read_at'];
    final parsed = readAt is String ? DateTime.tryParse(readAt) : null;
    if (parsed == null) throw _unexpected();
    return parsed;
  }

  @override
  Future<int> markAllRead() async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.notificationsReadAll,
      data: const <String, dynamic>{},
      options: _json,
    );
    try {
      return _int(_data(response.data)['updated_count']);
    } on FormatException {
      throw _unexpected();
    }
  }

  @override
  Future<ServerNotificationPreferences> fetchPreferences() async {
    final response = await _client.get<dynamic>(
      ApiEndpoints.notificationPreferences,
      options: _json,
    );
    return _preferences(_data(response.data));
  }

  @override
  Future<ServerNotificationPreferences> updatePreferences(
    Map<String, bool> changes,
  ) async {
    final response = await _client.patch<dynamic>(
      ApiEndpoints.notificationPreferences,
      data: {'preferences': changes},
      options: _json,
    );
    return _preferences(_data(response.data));
  }

  @override
  Future<void> acknowledge(String id) async {
    final response = await _client.post<dynamic>(
      ApiEndpoints.notificationAcknowledge(id),
      data: const <String, dynamic>{},
      options: _json,
    );
    if (_data(response.data)['acknowledged'] != true) throw _unexpected();
  }

  ServerNotificationPreferences _preferences(Map<String, dynamic> data) {
    final values = <String, bool>{};
    data.forEach((key, value) {
      if (value is! bool) throw _unexpected();
      values[key] = value;
    });
    return ServerNotificationPreferences(Map.unmodifiable(values));
  }

  /// The `{success, message, data}` envelope. A non-JSON body (the backend
  /// has returned HTML for some errors) or `success: false` is an error.
  Map<String, dynamic> _envelope(Object? body) {
    if (body is! Map) throw _unexpected();
    if (body['success'] == false) {
      final message = body['message'];
      throw ServerException(
        message is String && message.trim().isNotEmpty
            ? message
            : 'The server could not complete the request.',
      );
    }
    return body.cast<String, dynamic>();
  }

  Map<String, dynamic> _data(Object? body) {
    final data = _envelope(body)['data'];
    if (data is! Map) throw _unexpected();
    return data.cast<String, dynamic>();
  }

  static ServerException _unexpected() =>
      const ServerException('The server returned an unexpected response.');
}

/// One item of `GET /notifications`'s `data` list.
///
/// Required: `id`, `type`, `title`, `body`, `created_at`, and `read_at`
/// (null = unread). `data` is optional — API_EXAMPLES-FCM.txt omits it —
/// and is used only to choose which screen a tap opens. Throws
/// [FormatException] for anything else.
///
/// `type` is mapped through the same [NotificationType] list as pushes
/// (`"sos"` is an SOS alert, as the backend sends it); an unlisted type is
/// shown as a general notification rather than guessed.
AppNotification parseServerNotification(Map<String, dynamic> json) {
  final id = json['id'];
  final type = json['type'];
  final title = json['title'];
  final body = json['body'];
  final createdAt = json['created_at'];
  final readAt = json['read_at'];
  final data = json['data'];
  if ((id is! int && id is! String) || '$id'.isEmpty) {
    throw const FormatException('notification.id');
  }
  if (type is! String || title is! String || body is! String) {
    throw const FormatException('notification.type/title/body');
  }
  final received = createdAt is String ? DateTime.tryParse(createdAt) : null;
  if (received == null) throw const FormatException('notification.created_at');
  if (readAt != null && (readAt is! String || DateTime.tryParse(readAt) == null)) {
    throw const FormatException('notification.read_at');
  }
  if (data != null && data is! Map) {
    throw const FormatException('notification.data');
  }

  final payload = NotificationPayload.fromData({
    if (data is Map) ...data.cast<String, dynamic>(),
    'type': type,
  });
  final category = AppNotificationCategory.fromType(payload.type);
  return AppNotification(
    id: '$id',
    category: category,
    title: title.trim().isEmpty ? category.label : title.trim(),
    message: body.trim(),
    receivedAt: received,
    isRead: readAt != null,
    payload: payload,
  );
}

int _int(Object? value) {
  if (value is int) return value;
  throw const FormatException('expected an integer');
}
