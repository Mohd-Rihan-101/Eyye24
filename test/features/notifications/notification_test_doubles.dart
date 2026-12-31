import 'dart:async';

import 'package:eyye24_app/features/notifications/data/device_token_remote_data_source.dart';
import 'package:eyye24_app/features/notifications/data/local_notification_presenter.dart';
import 'package:eyye24_app/features/notifications/data/notification_history_remote_data_source.dart';
import 'package:eyye24_app/features/notifications/data/push_messaging_client.dart';
import 'package:eyye24_app/features/notifications/domain/app_notification.dart';
import 'package:eyye24_app/features/notifications/domain/notification_page.dart';
import 'package:eyye24_app/features/notifications/domain/notification_payload.dart';
import 'package:eyye24_app/features/notifications/domain/push_message.dart';
import 'package:eyye24_app/features/notifications/presentation/notification_tap_router.dart';

/// In-memory [PushMessagingClient]: tests push messages/tokens through the
/// `emit*` helpers and inspect the recorded calls. [deleteToken] issues a new
/// token on the next [getToken], like FCM does.
class FakePushMessagingClient implements PushMessagingClient {
  PushPermissionStatus permissionResult = PushPermissionStatus.granted;
  String? token = 'token-1';
  Object? getTokenError;
  Object? requestPermissionError;
  Object? deleteTokenError;
  PushMessage? initialMessage;

  @override
  bool osPresentsForegroundNotifications = false;

  int requestPermissionCount = 0;
  int deleteTokenCount = 0;
  int _generation = 1;

  final _tokenRefresh = StreamController<String>.broadcast(sync: true);
  final _foreground = StreamController<PushMessage>.broadcast(sync: true);
  final _opened = StreamController<PushMessage>.broadcast(sync: true);

  void emitTokenRefresh(String newToken) {
    token = newToken;
    _tokenRefresh.add(newToken);
  }

  void emitTokenRefreshError(Object error) => _tokenRefresh.addError(error);

  void emitForeground(PushMessage message) => _foreground.add(message);

  void emitOpened(PushMessage message) => _opened.add(message);

  @override
  String get platform => 'android';

  @override
  Future<void> configureForegroundPresentation() async {}

  @override
  Future<PushPermissionStatus> requestPermission() async {
    requestPermissionCount++;
    if (requestPermissionError != null) throw requestPermissionError!;
    return permissionResult;
  }

  /// What [currentPermission] reports (no prompt). Null = [permissionResult].
  PushPermissionStatus? currentPermissionResult;

  @override
  Future<PushPermissionStatus> currentPermission() async =>
      currentPermissionResult ?? permissionResult;

  @override
  Future<String?> getToken() async {
    if (getTokenError != null) throw getTokenError!;
    return token;
  }

  @override
  Future<void> deleteToken() async {
    deleteTokenCount++;
    if (deleteTokenError != null) throw deleteTokenError!;
    token = 'token-${++_generation}';
  }

  @override
  Stream<String> get onTokenRefresh => _tokenRefresh.stream;

  @override
  Stream<PushMessage> get onForegroundMessage => _foreground.stream;

  @override
  Stream<PushMessage> get onMessageOpenedApp => _opened.stream;

  @override
  Future<PushMessage?> getInitialMessage() async => initialMessage;
}

typedef ShownNotification = ({
  int id,
  AppNotificationChannel channel,
  String? title,
  String? body,
  String payload,
});

class FakeLocalNotificationPresenter implements LocalNotificationPresenter {
  final List<ShownNotification> shown = [];
  String? launchPayload;
  void Function(String? payload)? _onTap;

  /// Simulates the user tapping a locally displayed notification.
  void tap(String? payload) => _onTap!(payload);

  @override
  Future<void> initialize({
    required void Function(String? payload) onTap,
  }) async {
    _onTap = onTap;
  }

  @override
  Future<String?> getLaunchPayload() async => launchPayload;

  int cancelCheckInRingCount = 0;
  Object? cancelCheckInRingError;

  @override
  Future<void> cancelCheckInRing() async {
    cancelCheckInRingCount++;
    if (cancelCheckInRingError != null) throw cancelCheckInRingError!;
  }

  /// What [checkDelivery] reports.
  DeliveryCheck delivery = (appEnabled: true, sosChannel: SosChannelCheck.ok);

  @override
  Future<DeliveryCheck> checkDelivery() async => delivery;

  @override
  Future<void> show({
    required int id,
    required AppNotificationChannel channel,
    required String payload,
    String? title,
    String? body,
  }) async {
    shown.add((
      id: id,
      channel: channel,
      title: title,
      body: body,
      payload: payload,
    ));
  }
}

/// Records every call as `register:<token>` / `unregister:<deviceId>`, in
/// order.
class FakeDeviceTokenRemoteDataSource implements DeviceTokenRemoteDataSource {
  final List<String> calls = [];
  Object? registerError;
  Object? unregisterError;

  /// Thrown, one per call and in order, before [registerError] /
  /// [unregisterError] — for retry tests.
  final List<Object> registerFailures = [];
  final List<Object> unregisterFailures = [];

  /// The backend device id returned for a token. Default: a new record per
  /// token. `(_) => 'id-1'` simulates an upsert that keeps one record.
  String Function(String token) deviceIdFor = (token) => 'id-$token';

  @override
  Future<String> register({
    required String token,
    required String platform,
  }) async {
    calls.add('register:$token');
    if (registerFailures.isNotEmpty) throw registerFailures.removeAt(0);
    if (registerError != null) throw registerError!;
    return deviceIdFor(token);
  }

  @override
  Future<void> unregister({required String deviceId}) async {
    calls.add('unregister:$deviceId');
    if (unregisterFailures.isNotEmpty) throw unregisterFailures.removeAt(0);
    if (unregisterError != null) throw unregisterError!;
  }
}

/// Stand-in for the (proposed) notification inbox API. Serves [items] in
/// pages of [pageSize], unless [fetchImpl] is set (to fail or delay page 1).
class FakeNotificationHistoryRemoteDataSource
    implements NotificationHistoryRemoteDataSource {
  FakeNotificationHistoryRemoteDataSource([this.items = const []]);

  List<AppNotification> items;
  Future<List<AppNotification>> Function()? fetchImpl;
  int pageSize = 1000;
  int fetchCount = 0;

  /// When set and it returns a future for a page, that request waits for it.
  Future<void>? Function(int page)? gate;
  final List<int> requestedPages = [];

  /// Null = count the unread [items].
  int? unreadCount;
  Object? unreadCountError;
  Object? markReadError;
  Object? markAllReadError;
  Object? fetchPageError;

  /// `read:<id>` / `read-all`, in order.
  final List<String> calls = [];

  @override
  Future<NotificationPage> fetchPage({
    int page = 1,
    int perPage = 20,
    bool unreadOnly = false,
  }) async {
    fetchCount++;
    requestedPages.add(page);
    // Answers with the items as they were when the request was made, even
    // if [gate] holds it open while the test changes [items].
    final snapshot = [...items];
    final hold = gate?.call(page);
    if (hold != null) await hold;
    if (fetchImpl != null && page == 1) {
      final list = await fetchImpl!();
      return NotificationPage(
        items: list,
        currentPage: 1,
        perPage: perPage,
        total: list.length,
        lastPage: 1,
      );
    }
    if (fetchPageError != null) throw fetchPageError!;
    final lastPage = snapshot.isEmpty ? 1 : (snapshot.length / pageSize).ceil();
    final start = (page - 1) * pageSize;
    return NotificationPage(
      items: snapshot.skip(start).take(pageSize).toList(),
      currentPage: page,
      perPage: perPage,
      total: snapshot.length,
      lastPage: lastPage,
    );
  }

  @override
  Future<int> fetchUnreadCount() async {
    if (unreadCountError != null) throw unreadCountError!;
    return unreadCount ?? items.where((item) => !item.isRead).length;
  }

  /// When set, every [markRead] waits for it (to test a request in flight).
  Future<void>? markReadGate;

  @override
  Future<DateTime> markRead(String id) async {
    calls.add('read:$id');
    final hold = markReadGate;
    if (hold != null) await hold;
    if (markReadError != null) throw markReadError!;
    return DateTime.utc(2026, 10, 18, 10, 10);
  }

  @override
  Future<int> markAllRead() async {
    calls.add('read-all');
    if (markAllReadError != null) throw markAllReadError!;
    return items.where((item) => !item.isRead).length;
  }
}

/// Stand-in for `GET/PATCH /notifications/preferences`: holds [values] like
/// the server would, and records `patch:<json>` calls.
class FakeNotificationPreferencesRemoteDataSource
    implements NotificationPreferencesRemoteDataSource {
  FakeNotificationPreferencesRemoteDataSource(this.values);

  Map<String, bool> values;
  Object? fetchError;
  Object? updateError;
  int fetchCount = 0;
  final List<Map<String, bool>> patches = [];

  /// When set, each update waits for it before answering.
  Future<void>? updateGate;

  @override
  Future<ServerNotificationPreferences> fetchPreferences() async {
    fetchCount++;
    if (fetchError != null) throw fetchError!;
    return ServerNotificationPreferences(Map.of(values));
  }

  @override
  Future<ServerNotificationPreferences> updatePreferences(
    Map<String, bool> changes,
  ) async {
    patches.add(changes);
    if (updateGate != null) await updateGate;
    if (updateError != null) throw updateError!;
    values = {...values, ...changes};
    return ServerNotificationPreferences(Map.of(values));
  }
}

class RecordingTapRouter implements NotificationTapRouter {
  final List<NotificationPayload> taps = [];

  @override
  void handleTap(NotificationPayload payload) => taps.add(payload);
}
