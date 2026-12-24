import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/config/app_config.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/app_router.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/widgets/app_error_view.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_providers.dart';
import 'package:eyye24_app/features/home/presentation/widgets/home_header.dart';
import 'package:eyye24_app/features/notifications/data/notification_history_remote_data_source.dart';
import 'package:eyye24_app/features/notifications/domain/app_notification.dart';
import 'package:eyye24_app/features/notifications/domain/notification_payload.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/inbox_sos_status_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_center_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/sos/domain/sos_alert.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';
import 'package:eyye24_app/main.dart';

import '../../support/subscription_test_doubles.dart';
import '../auth/test_doubles.dart';
import '../family/family_test_doubles.dart';
import '../sos/sos_test_doubles.dart';
import 'notification_test_doubles.dart';

// F7 (docs/SOS_DELIVERY_INVESTIGATION.md): the server inbox as the way a
// member sees an SOS whose push did not arrive. Fakes only; nothing here
// calls a server.

/// One `GET /notifications` item in the shape verified live on 2026-12-17
/// with a receiver account (values here are made up).
Map<String, dynamic> _liveSosRecord({
  int id = 40,
  String sosId = '24',
  String familyId = '29',
  String? readAt,
  String createdAt = '2026-12-17T10:00:00.000000Z',
}) => {
  'id': id,
  'user_id': 1,
  'type': 'sos',
  'title': 'Emergency SOS',
  'body': 'A Safe Circle member needs help',
  'data': {
    'type': 'sos',
    'sos_id': sosId,
    'family_id': familyId,
    'notification_id': '$id',
  },
  'read_at': readAt,
  'acknowledged_at': null,
  'created_at': createdAt,
  'updated_at': createdAt,
};

AppNotification _sos({
  int id = 40,
  String sosId = '24',
  String familyId = '29',
  bool read = false,
  String createdAt = '2026-12-17T10:00:00.000000Z',
}) => parseServerNotification(
  _liveSosRecord(
    id: id,
    sosId: sosId,
    familyId: familyId,
    readAt: read ? '2026-12-17T10:05:00.000000Z' : null,
    createdAt: createdAt,
  ),
);

/// A `sos_resolved` / `sos_acknowledged` record (`SosNotifier`).
AppNotification _update(int id, String type, String title) =>
    parseServerNotification({
      ..._liveSosRecord(id: id),
      'type': type,
      'title': title,
      'body': 'Body $id',
      'data': {
        'type': type,
        'sos_id': '24',
        'family_id': '29',
        'notification_id': '$id',
      },
    });

AppNotification _general(int id, {DateTime? at}) => AppNotification(
  id: '$id',
  category: AppNotificationCategory.general,
  title: 'Update $id',
  message: 'Body $id',
  receivedAt: at ?? DateTime.utc(2026, 12, 17, 11),
  payload: NotificationPayload.fromData(const {'type': 'something_else'}),
);

SosAlert _alert(String sosId, {String familyId = '29', bool active = true}) =>
    sosTestAlert(
      sosId: sosId,
      familyId: familyId,
      triggeredBy: '7',
      status: active ? SosStatus.active : SosStatus.resolved,
    );

/// Mutable clock behind [notificationClockProvider].
class _Clock {
  DateTime now = DateTime(2026, 12, 17, 12);
  DateTime call() => now;
  void advance(Duration by) => now = now.add(by);
}

/// A signed-in container with the server inbox [history] and SOS API [sos].
Future<ProviderContainer> _signedIn({
  required FakeNotificationHistoryRemoteDataSource? history,
  FakeSosRemoteDataSource? sos,
  _Clock? clock,
}) async {
  final container = ProviderContainer(
    overrides: [
      ...activeSubscriptionOverrides,
      authLocalStorageProvider.overrideWithValue(
        FakeAuthLocalStorage()..token = 'stored-token',
      ),
      notificationHistoryRemoteDataSourceProvider.overrideWithValue(history),
      sosApiEnabledProvider.overrideWithValue(sos != null),
      sosRemoteDataSourceProvider.overrideWithValue(sos),
      notificationClockProvider.overrideWithValue((clock ?? _Clock()).call),
    ],
  );
  addTearDown(container.dispose);
  container.listen(notificationCenterProvider, (_, _) {});
  container.listen(inboxSosStatusProvider, (_, _) {});
  container.listen(unreadActiveSosCountProvider, (_, _) {});
  container
      .read(authSessionProvider.notifier)
      .setAuthenticated(user: testAuthUserComplete, isProfileComplete: true);
  await pumpEventQueue();
  return container;
}

/// The whole app through the real router, landing on Home.
Future<ProviderContainer> _app(
  WidgetTester tester, {
  required FakeNotificationHistoryRemoteDataSource history,
  required FakeSosRemoteDataSource sos,
  _Clock? clock,
}) async {
  final container = ProviderContainer(
    overrides: [
      ...activeSubscriptionOverrides,
      authRemoteDataSourceProvider.overrideWithValue(
        FakeAuthRemoteDataSource()
          ..fetchMeImpl = () async =>
              MeResult(user: testAuthUserComplete, isProfileComplete: true),
      ),
      authLocalStorageProvider.overrideWithValue(
        FakeAuthLocalStorage()..token = 'stored-token',
      ),
      familyRemoteDataSourceProvider.overrideWithValue(
        FakeFamilyRemoteDataSource(),
      ),
      notificationHistoryRemoteDataSourceProvider.overrideWithValue(history),
      sosApiEnabledProvider.overrideWithValue(true),
      sosRemoteDataSourceProvider.overrideWithValue(sos),
      notificationClockProvider.overrideWithValue((clock ?? _Clock()).call),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const EyyeApp()),
  );
  await tester.pump(const Duration(milliseconds: 2300)); // Splash
  await tester.pumpAndSettle();
  return container;
}

Future<void> _openNotifications(
  WidgetTester tester,
  ProviderContainer container,
) async {
  container.read(goRouterProvider).push(RoutePaths.notifications);
  await tester.pumpAndSettle();
}

String _location(ProviderContainer container) => container
    .read(goRouterProvider)
    .routerDelegate
    .currentConfiguration
    .last
    .matchedLocation;

void main() {
  group('inbox flag', () {
    test('production always uses the inbox; development follows the '
        'EYYE24_NOTIFICATION_INBOX_API define', () {
      for (final flag in [true, false]) {
        expect(
          resolveNotificationInboxEnabled(isProduction: true, inboxFlag: flag),
          isTrue,
        );
        expect(
          resolveNotificationInboxEnabled(isProduction: false, inboxFlag: flag),
          flag,
        );
      }
    });

    test('a release build with dart_defines/production.json uses the inbox '
        '(production.json itself is unchanged)', () {
      final defines =
          (jsonDecode(File('dart_defines/production.json').readAsStringSync())
                  as Map)
              .cast<String, Object?>();
      expect(defines.containsKey('EYYE24_NOTIFICATION_INBOX_API'), isFalse);
      expect(
        resolveNotificationInboxEnabled(
          isProduction: defines['APP_ENV'] == 'production',
          inboxFlag: false,
        ),
        isTrue,
      );
    });
  });

  group('server SOS record (live format)', () {
    test('parses as an unread emergency alert that points at its SOS', () {
      final item = _sos();
      expect(item.id, '40');
      expect(item.category, AppNotificationCategory.sosAlert);
      expect(item.title, 'Emergency SOS');
      expect(item.message, 'A Safe Circle member needs help');
      expect(item.isRead, isFalse);
      expect(item.payload!.data['sos_id'], '24');
      expect(item.payload!.data['family_id'], '29');
      expect(inboxSosKey(item), (familyId: '29', sosId: '24'));
    });

    test('read_at set means read', () {
      expect(_sos(read: true).isRead, isTrue);
    });

    test('a record without valid ids is never treated as an alert', () {
      final item = parseServerNotification({
        ..._liveSosRecord(),
        'data': {'type': 'sos', 'sos_id': '0', 'family_id': '29'},
      });
      expect(item.category, AppNotificationCategory.sosAlert);
      expect(inboxSosKey(item), isNull);
    });
  });

  group('SOS status from Get SOS Details', () {
    test('an active alert is active; a resolved one is not shown as active '
        'and is not counted for the Home bell', () async {
      final sos = FakeSosRemoteDataSource()
        ..detailsById['24'] = _alert('24')
        ..detailsById['25'] = _alert('25', active: false);
      final history = FakeNotificationHistoryRemoteDataSource([
        _sos(id: 41, sosId: '25'),
        _sos(id: 40, sosId: '24'),
      ]);
      final c = await _signedIn(history: history, sos: sos);

      final statuses = c.read(inboxSosStatusProvider);
      expect(statuses[(familyId: '29', sosId: '24')], InboxSosStatus.active);
      expect(statuses[(familyId: '29', sosId: '25')], InboxSosStatus.resolved);
      expect(c.read(unreadActiveSosCountProvider), 1);
      expect(sos.acknowledgeCalls, isEmpty);
      expect(sos.resolveCalls, isEmpty);
      expect(history.calls, isEmpty, reason: 'nothing marked read');
    });

    test('a READ active alert does not light the Home bell', () async {
      final sos = FakeSosRemoteDataSource()..detailsById['24'] = _alert('24');
      final c = await _signedIn(
        history: FakeNotificationHistoryRemoteDataSource([_sos(read: true)]),
        sos: sos,
      );
      expect(
        c.read(inboxSosStatusProvider)[(familyId: '29', sosId: '24')],
        InboxSosStatus.active,
      );
      expect(c.read(unreadActiveSosCountProvider), 0);
    });

    test('SOS updates are never checked and never count as an active SOS, '
        'even while that alert is active', () async {
      final sos = FakeSosRemoteDataSource()..detailsById['24'] = _alert('24');
      final updates = [
        _update(51, 'sos_resolved', 'SOS resolved'),
        _update(50, 'sos_acknowledged', 'SOS acknowledged'),
      ];
      final c = await _signedIn(
        history: FakeNotificationHistoryRemoteDataSource(updates),
        sos: sos,
      );
      expect(updates.map(inboxSosKey), everyElement(isNull));
      expect(sos.detailCalls, isEmpty);
      expect(c.read(inboxSosStatusProvider), isEmpty);
      expect(c.read(unreadActiveSosCountProvider), 0);
    });

    test('checks at most the 5 newest SOS records, one alert once', () async {
      final sos = FakeSosRemoteDataSource();
      final history = FakeNotificationHistoryRemoteDataSource([
        for (var i = 0; i < 7; i++) _sos(id: 100 - i, sosId: '${50 - i}'),
        _sos(id: 10, sosId: '50'), // the same alert again
      ]);
      await _signedIn(history: history, sos: sos);
      expect(sos.detailCalls, ['50', '49', '48', '47', '46']);
    });

    test('a resolved alert is never checked again; an active one at most '
        'once per minute', () async {
      final clock = _Clock();
      final sos = FakeSosRemoteDataSource()
        ..detailsById['24'] = _alert('24')
        ..detailsById['25'] = _alert('25', active: false);
      final history = FakeNotificationHistoryRemoteDataSource([
        _sos(id: 41, sosId: '25'),
        _sos(id: 40, sosId: '24'),
      ]);
      final c = await _signedIn(history: history, sos: sos, clock: clock);
      expect(sos.detailCalls, ['25', '24']);

      clock.advance(const Duration(seconds: 10));
      await c.read(notificationCenterProvider.notifier).load();
      await pumpEventQueue();
      expect(sos.detailCalls, ['25', '24'], reason: 'within a minute');

      clock.advance(const Duration(seconds: 61));
      await c.read(notificationCenterProvider.notifier).load();
      await pumpEventQueue();
      expect(sos.detailCalls, ['25', '24', '24']);
    });

    test('an alert the server resolved later stops being active', () async {
      final clock = _Clock();
      final sos = FakeSosRemoteDataSource()..detailsById['24'] = _alert('24');
      final history = FakeNotificationHistoryRemoteDataSource([_sos()]);
      final c = await _signedIn(history: history, sos: sos, clock: clock);
      expect(c.read(unreadActiveSosCountProvider), 1);

      sos.detailsById['24'] = _alert('24', active: false);
      clock.advance(const Duration(seconds: 61));
      await c.read(notificationCenterProvider.notifier).load();
      await pumpEventQueue();
      expect(
        c.read(inboxSosStatusProvider)[(familyId: '29', sosId: '24')],
        InboxSosStatus.resolved,
      );
      expect(c.read(unreadActiveSosCountProvider), 0);
    });

    test(
      'a failed check (404, offline) is "unavailable", never active',
      () async {
        final sos = FakeSosRemoteDataSource()
          ..detailsErrorById['24'] = const ServerException(
            'gone',
            statusCode: 404,
          )
          ..detailsErrorById['25'] = const NetworkException('offline');
        final c = await _signedIn(
          history: FakeNotificationHistoryRemoteDataSource([
            _sos(id: 41, sosId: '25'),
            _sos(id: 40, sosId: '24'),
          ]),
          sos: sos,
        );
        final statuses = c.read(inboxSosStatusProvider);
        expect(
          statuses[(familyId: '29', sosId: '24')],
          InboxSosStatus.unavailable,
        );
        expect(
          statuses[(familyId: '29', sosId: '25')],
          InboxSosStatus.unavailable,
        );
        expect(c.read(unreadActiveSosCountProvider), 0);
      },
    );

    test('401 from Get SOS Details ends the session', () async {
      final sos = FakeSosRemoteDataSource()
        ..detailsError = const UnauthorizedException('no', statusCode: 401);
      final c = await _signedIn(
        history: FakeNotificationHistoryRemoteDataSource([_sos()]),
        sos: sos,
      );
      expect(
        c.read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
    });

    test('nothing is checked while the inbox API is off', () async {
      final sos = FakeSosRemoteDataSource();
      final c = await _signedIn(history: null, sos: sos);
      expect(c.read(inboxSosStatusProvider), isEmpty);
      expect(sos.detailCalls, isEmpty);
    });
  });

  group('inbox errors', () {
    test('401 on GET /notifications ends the session', () async {
      final history = FakeNotificationHistoryRemoteDataSource()
        ..fetchPageError = const UnauthorizedException('no', statusCode: 401);
      final c = await _signedIn(history: history);
      expect(
        c.read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
    });

    test('403 is shown as an error and does not sign out', () async {
      final history = FakeNotificationHistoryRemoteDataSource()
        ..fetchPageError = const UnauthorizedException('no', statusCode: 403);
      final c = await _signedIn(history: history);
      expect(
        c.read(authSessionProvider).status,
        AuthSessionStatus.authenticated,
      );
      expect(c.read(notificationCenterProvider).error, isNotNull);
    });

    test('401 when marking a tapped record read ends the session', () async {
      final history = FakeNotificationHistoryRemoteDataSource([_sos()]);
      final c = await _signedIn(history: history);
      history.markReadError = const UnauthorizedException(
        'no',
        statusCode: 401,
      );
      await c.read(notificationCenterProvider.notifier).markRead('40');
      expect(
        c.read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
    });
  });

  group('Notifications screen (real router)', () {
    testWidgets('server SOS records come first under "Emergency alerts", '
        'with their server status', (tester) async {
      final sos = FakeSosRemoteDataSource()
        ..detailsById['24'] = _alert('24')
        ..detailsById['25'] = _alert('25', active: false);
      final history = FakeNotificationHistoryRemoteDataSource([
        _general(1), // newest, but not an emergency
        _sos(id: 41, sosId: '25', createdAt: '2026-12-16T10:00:00Z'),
        _sos(id: 40, sosId: '24'),
      ]);
      final c = await _app(tester, history: history, sos: sos);
      await _openNotifications(tester, c);

      expect(find.text('Emergency alerts'), findsOneWidget);
      expect(find.text('Other notifications'), findsOneWidget);
      expect(find.text('Emergency SOS'), findsNWidgets(2));
      final sosTop = tester.getTopLeft(find.byKey(const ValueKey('40'))).dy;
      final generalTop = tester.getTopLeft(find.byKey(const ValueKey('1'))).dy;
      expect(sosTop, lessThan(generalTop));
      expect(
        tester.getTopLeft(find.text('Other notifications')).dy,
        lessThan(generalTop),
      );

      expect(find.byKey(const ValueKey('sos-status-Active')), findsOneWidget);
      expect(find.byKey(const ValueKey('sos-status-Resolved')), findsOneWidget);
      // Only the active alert keeps the URGENT tag.
      expect(find.text('URGENT'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('41')),
          matching: find.text('URGENT'),
        ),
        findsNothing,
      );
      expect(sos.acknowledgeCalls, isEmpty);
      expect(history.calls, isEmpty, reason: 'nothing read without a tap');
    });

    testWidgets('SOS updates sit under "Other notifications" with their own '
        'icon and label, not urgent; a tap opens the alert and marks the '
        'record read once', (tester) async {
      final sos = FakeSosRemoteDataSource()
        ..detailsById['24'] = _alert('24', active: false);
      final history = FakeNotificationHistoryRemoteDataSource([
        _update(51, 'sos_resolved', 'SOS resolved'),
        _update(50, 'sos_acknowledged', 'SOS acknowledged'),
        _sos(id: 40),
      ]);
      final c = await _app(tester, history: history, sos: sos);
      await _openNotifications(tester, c);

      final other = tester.getTopLeft(find.text('Other notifications')).dy;
      for (final (id, icon) in [
        ('51', Icons.check_circle_rounded),
        ('50', Icons.done_all_rounded),
      ]) {
        final card = find.byKey(ValueKey(id));
        Finder inCard(Finder matching) =>
            find.descendant(of: card, matching: matching);
        expect(tester.getTopLeft(card).dy, greaterThan(other));
        expect(inCard(find.byIcon(icon)), findsOneWidget);
        expect(inCard(find.textContaining('SOS update · ')), findsOneWidget);
        expect(inCard(find.text('URGENT')), findsNothing);
        expect(inCard(find.text('Resolved')), findsNothing);
      }
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('40'))).dy,
        lessThan(other),
      );

      await tester.tap(find.text('SOS resolved'));
      await tester.pumpAndSettle();
      expect(_location(c), '/sos/alerts/29/24');
      expect(history.calls, ['read:51']);
    });

    testWidgets('without SOS records the list has no section headings', (
      tester,
    ) async {
      final c = await _app(
        tester,
        history: FakeNotificationHistoryRemoteDataSource([_general(1)]),
        sos: FakeSosRemoteDataSource(),
      );
      await _openNotifications(tester, c);
      expect(find.text('Update 1'), findsOneWidget);
      expect(find.text('Emergency alerts'), findsNothing);
      expect(find.text('Other notifications'), findsNothing);
    });

    testWidgets('tapping an SOS record opens that alert (data.family_id / '
        'data.sos_id) and acknowledges nothing', (tester) async {
      final sos = FakeSosRemoteDataSource()..detailsById['24'] = _alert('24');
      final history = FakeNotificationHistoryRemoteDataSource([_sos()]);
      final c = await _app(tester, history: history, sos: sos);
      await _openNotifications(tester, c);

      await tester.tap(find.text('Emergency SOS'));
      await tester.pumpAndSettle();

      expect(_location(c), '/sos/alerts/29/24');
      expect(history.calls, ['read:40'], reason: 'the user tapped it');
      expect(sos.acknowledgeCalls, isEmpty);
      expect(find.text('Acknowledge'), findsOneWidget);
    });

    testWidgets('empty server inbox: the empty state, without the '
        '"while the app was open" note', (tester) async {
      final c = await _app(
        tester,
        history: FakeNotificationHistoryRemoteDataSource(),
        sos: FakeSosRemoteDataSource(),
      );
      await _openNotifications(tester, c);
      expect(find.text('No notifications yet'), findsOneWidget);
      expect(find.textContaining('while the app was open'), findsNothing);
    });

    testWidgets('a failed load shows the error view with Retry', (
      tester,
    ) async {
      final history = FakeNotificationHistoryRemoteDataSource()
        ..fetchPageError = const ServerException('boom', statusCode: 500);
      final c = await _app(
        tester,
        history: history,
        sos: FakeSosRemoteDataSource(),
      );
      await _openNotifications(tester, c);
      expect(find.byType(AppErrorView), findsOneWidget);
    });

    testWidgets('401 while loading the inbox returns to Login', (tester) async {
      final history = FakeNotificationHistoryRemoteDataSource([_sos()]);
      final c = await _app(
        tester,
        history: history,
        sos: FakeSosRemoteDataSource(),
      );
      history.fetchPageError = const UnauthorizedException(
        'no',
        statusCode: 401,
      );
      await _openNotifications(tester, c);
      await tester.pumpAndSettle();
      expect(
        c.read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
      expect(_location(c), startsWith('/auth/'));
    });

    testWidgets('refreshes every 45 s while open and in the foreground, '
        'never while the app is in the background', (tester) async {
      final clock = _Clock();
      final history = FakeNotificationHistoryRemoteDataSource([_general(1)]);
      final c = await _app(
        tester,
        history: history,
        sos: FakeSosRemoteDataSource(),
        clock: clock,
      );
      await _openNotifications(tester, c);
      final opened = history.fetchCount;

      clock.advance(const Duration(seconds: 46));
      await tester.pump(NotificationCenterController.openRefreshInterval);
      await tester.pumpAndSettle();
      expect(history.fetchCount, opened + 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      clock.advance(const Duration(seconds: 46));
      await tester.pump(NotificationCenterController.openRefreshInterval);
      await tester.pumpAndSettle();
      expect(history.fetchCount, opened + 1, reason: 'in the background');

      // Back to the foreground for the next tests (this resume reloads once).
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    });

    testWidgets('returning to the app reloads the inbox (throttled)', (
      tester,
    ) async {
      final clock = _Clock();
      final history = FakeNotificationHistoryRemoteDataSource([_general(1)]);
      await _app(
        tester,
        history: history,
        sos: FakeSosRemoteDataSource(),
        clock: clock,
      );
      final before = history.fetchCount;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      clock.advance(const Duration(seconds: 31));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(history.fetchCount, before + 1);
    });
  });

  group('Home bell', () {
    testWidgets('an unread SOS the server says is active turns the bell '
        'into an emergency badge', (tester) async {
      final sos = FakeSosRemoteDataSource()..detailsById['24'] = _alert('24');
      await _app(
        tester,
        history: FakeNotificationHistoryRemoteDataSource([_sos()]),
        sos: sos,
      );
      expect(
        find.byKey(const ValueKey('notification-sos-badge')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('active emergency alert')),
        findsOneWidget,
      );
    });

    testWidgets('an unread but RESOLVED SOS keeps the ordinary unread badge', (
      tester,
    ) async {
      final sos = FakeSosRemoteDataSource()
        ..detailsById['24'] = _alert('24', active: false);
      await _app(
        tester,
        history: FakeNotificationHistoryRemoteDataSource([_sos()]),
        sos: sos,
      );
      expect(
        find.byKey(const ValueKey('notification-sos-badge')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('notification-unread-badge')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('active emergency alert')),
        findsNothing,
      );
    });

    testWidgets(
      'HomeHeader: never a zero badge while an active SOS is unread',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: HomeHeader(
                onProfileTap: () {},
                onNotificationsTap: () {},
                hasActiveSos: true,
              ),
            ),
          ),
        );
        expect(
          find.byKey(const ValueKey('notification-sos-badge')),
          findsOneWidget,
        );
        expect(find.text('1'), findsOneWidget);
      },
    );
  });
}
