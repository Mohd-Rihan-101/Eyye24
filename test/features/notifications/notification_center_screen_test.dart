import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/demo/demo_mode.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/theme/app_colors.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/notifications/data/notification_history_remote_data_source.dart';
import 'package:eyye24_app/features/notifications/domain/app_notification.dart';
import 'package:eyye24_app/features/notifications/domain/notification_payload.dart';
import 'package:eyye24_app/features/notifications/domain/push_message.dart';
import 'package:eyye24_app/features/notifications/presentation/notification_tap_router.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_center_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/notifications/presentation/screens/notification_center_screen.dart';
import 'package:eyye24_app/features/notifications/presentation/utils/notification_time.dart';
import 'package:eyye24_app/features/notifications/presentation/widgets/notification_list_item.dart';

import '../family/family_test_doubles.dart';
import 'notification_test_doubles.dart';

/// The screen for a signed-in user. [history] null = no notification-list
/// API (today's reality); taps are recorded instead of navigating.
Widget _wrap({
  RecordingTapRouter? taps,
  bool demoMode = true,
  FakeNotificationHistoryRemoteDataSource? history,
}) => ProviderScope(
  overrides: [
    ...familyTestOverrides(FakeFamilyRemoteDataSource()),
    notificationTapRouterProvider.overrideWithValue(
      taps ?? RecordingTapRouter(),
    ),
    notificationHistoryRemoteDataSourceProvider.overrideWithValue(history),
    demoModeProvider.overrideWithValue(demoMode),
  ],
  child: MaterialApp(
    theme: AppTheme.light,
    home: const NotificationCenterScreen(),
  ),
);

NotificationCenterController _controller(WidgetTester tester) =>
    ProviderScope.containerOf(
      tester.element(find.byType(NotificationCenterScreen)),
    ).read(notificationCenterProvider.notifier);

void _receive(
  WidgetTester tester, {
  required String id,
  required String type,
  String? title,
  String? body,
}) {
  final data = {'type': type};
  _controller(tester).addFromPush(
    PushMessage(messageId: id, title: title, body: body, data: data),
    NotificationPayload.fromData(data),
  );
}

Color _surfaceOf(WidgetTester tester, Finder item) => tester
    .widget<Material>(
      find.descendant(of: item, matching: find.byType(Material)).first,
    )
    .color!;

void main() {
  testWidgets('empty state: title, guidance, and an honest note that this is '
      'not a synced history', (tester) async {
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('No notifications yet'), findsOneWidget);
    expect(find.textContaining('not synced with your account'), findsOneWidget);
    expect(find.byType(NotificationListItem), findsNothing);
    expect(find.text('Mark all read'), findsNothing);
  });

  testWidgets('a received push is listed unread; tapping it marks it read and '
      'reuses the notification tap router', (tester) async {
    final taps = RecordingTapRouter();
    await tester.pumpWidget(_wrap(taps: taps));
    _receive(
      tester,
      id: 'm1',
      type: 'family_invitation',
      title: 'Family invitation',
      body: 'Asha invited you',
    );
    await tester.pumpAndSettle();

    final item = find.byType(NotificationListItem);
    expect(item, findsOneWidget);
    expect(find.text('Family invitation'), findsOneWidget);
    expect(find.text('Asha invited you'), findsOneWidget);
    expect(find.text('Family invitation · Just now'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('notification-unread-dot')),
      findsOneWidget,
    );
    expect(_surfaceOf(tester, item), AppColors.primarySoft);
    expect(find.text('No notifications yet'), findsNothing);

    await tester.tap(item);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('notification-unread-dot')), findsNothing);
    expect(_surfaceOf(tester, item), AppColors.surface);
    expect(taps.taps.single.type, NotificationType.familyInvitation);
  });

  testWidgets('an SOS alert is emphasised as urgent, read or not, and a type '
      'with no screen of its own does not navigate', (tester) async {
    final taps = RecordingTapRouter();
    await tester.pumpWidget(_wrap(taps: taps));
    _receive(tester, id: 'm2', type: 'sos_alert', title: 'SOS');
    await tester.pumpAndSettle();

    final item = find.byType(NotificationListItem);
    expect(find.text('URGENT'), findsOneWidget);
    expect(find.text('SAMPLE'), findsNothing);
    expect(find.byIcon(Icons.sos_rounded), findsOneWidget);
    expect(_surfaceOf(tester, item), AppColors.sosEmergencyBackground);

    await tester.tap(item);
    await tester.pumpAndSettle();

    expect(find.text('URGENT'), findsOneWidget);
    expect(find.byKey(const ValueKey('notification-unread-dot')), findsNothing);
    expect(taps.taps, isEmpty);
  });

  testWidgets('a push without a title falls back to its type label; an '
      'unrecognised type is a general notification', (tester) async {
    await tester.pumpWidget(_wrap());
    _receive(tester, id: 'm3', type: 'something_new', body: 'Hello');
    await tester.pumpAndSettle();

    expect(find.text('Notification'), findsOneWidget);
    expect(find.text('Hello'), findsOneWidget);
    expect(find.byIcon(Icons.notifications_rounded), findsOneWidget);
  });

  testWidgets('Mark all read clears every unread indicator', (tester) async {
    await tester.pumpWidget(_wrap());
    _receive(tester, id: 'a', type: 'family_invitation', title: 'One');
    _receive(tester, id: 'b', type: 'sos_alert', title: 'Two');
    await tester.pumpAndSettle();

    // Newest first.
    expect(
      tester.getTopLeft(find.text('Two')).dy,
      lessThan(tester.getTopLeft(find.text('One')).dy),
    );
    expect(
      find.byKey(const ValueKey('notification-unread-dot')),
      findsNWidgets(2),
    );

    await tester.tap(find.text('Mark all read'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('notification-unread-dot')), findsNothing);
    expect(find.text('Mark all read'), findsNothing);
  });

  for (final demoMode in [true, false]) {
    testWidgets('no sample notifications exist, in demo mode or not '
        '(demo mode: $demoMode)', (tester) async {
      await tester.pumpWidget(_wrap(demoMode: demoMode));
      await tester.pumpAndSettle();

      expect(find.text('No notifications yet'), findsOneWidget);
      expect(find.byType(NotificationListItem), findsNothing);
      expect(find.text('Clear samples'), findsNothing);
      expect(find.textContaining('design preview'), findsNothing);
      expect(find.text('SAMPLE'), findsNothing);
      for (final title in const [
        'Emergency alert',
        'Family invitation',
        'Safety reminder',
        'New member joined',
        'Welcome to EYYE24',
      ]) {
        expect(find.text(title), findsNothing);
      }
      // No invented unread count either.
      expect(find.textContaining('unread'), findsNothing);
    });
  }

  group('server inbox UI wiring (API not enabled in the app yet)', () {
    AppNotification item(int id, {bool isRead = false}) => AppNotification(
      id: '$id',
      category: AppNotificationCategory.general,
      title: 'Server notification $id',
      message: 'Body $id',
      receivedAt: DateTime.now().subtract(Duration(minutes: id)),
      isRead: isRead,
    );

    Finder banner() => find.byKey(const ValueKey('notification-error-banner'));

    testWidgets('the first open loads once (no duplicate request)', (
      tester,
    ) async {
      final history = FakeNotificationHistoryRemoteDataSource([item(1)]);
      await tester.pumpWidget(_wrap(history: history));
      await tester.pumpAndSettle();

      expect(history.fetchCount, 1);
      expect(find.text('Server notification 1'), findsOneWidget);
    });

    testWidgets('opening the screen after Home already loaded the list '
        'reloads it', (tester) async {
      final history = FakeNotificationHistoryRemoteDataSource([item(1)]);
      final container = ProviderContainer(
        overrides: [
          ...familyTestOverrides(FakeFamilyRemoteDataSource()),
          notificationTapRouterProvider.overrideWithValue(RecordingTapRouter()),
          notificationHistoryRemoteDataSourceProvider.overrideWithValue(
            history,
          ),
          demoModeProvider.overrideWithValue(false),
        ],
      );
      addTearDown(container.dispose);
      // What the Home badge does: keeps the list alive and loaded.
      container.listen(notificationCenterProvider, (_, _) {});
      await tester.pumpAndSettle();
      expect(history.fetchCount, 1);

      history.items = [item(0), item(1)];
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const NotificationCenterScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(history.fetchCount, 2);
      expect(find.text('Server notification 0'), findsOneWidget);
    });

    testWidgets('pull-to-refresh reloads the list', (tester) async {
      final history = FakeNotificationHistoryRemoteDataSource([item(1)]);
      await tester.pumpWidget(_wrap(history: history));
      await tester.pumpAndSettle();
      history.items = [item(0), item(1)];

      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(history.fetchCount, 2);
      expect(find.text('Server notification 0'), findsOneWidget);
    });

    testWidgets('pull-to-refresh also works on an empty server list', (
      tester,
    ) async {
      final history = FakeNotificationHistoryRemoteDataSource();
      await tester.pumpWidget(_wrap(history: history));
      await tester.pumpAndSettle();
      history.items = [item(1)];

      await tester.fling(
        find.byType(SingleChildScrollView),
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();

      expect(find.text('Server notification 1'), findsOneWidget);
    });

    testWidgets('"Load more" requests the next page once and shows progress '
        'while it runs', (tester) async {
      final history = FakeNotificationHistoryRemoteDataSource([
        for (var i = 1; i <= 4; i++) item(i),
      ])..pageSize = 2;
      final page2 = Completer<void>();
      history.gate = (page) => page == 2 ? page2.future : null;
      await tester.pumpWidget(_wrap(history: history));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Load more'));
      await tester.pump();
      expect(find.text('Load more'), findsNothing);
      expect(
        find.byKey(const ValueKey('notification-load-more-progress')),
        findsOneWidget,
      );
      // Scrolling near the end while the page is loading sends nothing new.
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pump();

      page2.complete();
      await tester.pumpAndSettle();

      expect(history.requestedPages.where((p) => p == 2), hasLength(1));
      expect(find.text('Server notification 4'), findsOneWidget);
      expect(find.text('Load more'), findsNothing);
    });

    testWidgets('scrolling near the end loads the next page, at most one '
        'request at a time', (tester) async {
      final history = FakeNotificationHistoryRemoteDataSource([
        for (var i = 1; i <= 40; i++) item(i),
      ])..pageSize = 20;
      final page2 = Completer<void>();
      history.gate = (page) => page == 2 ? page2.future : null;
      await tester.pumpWidget(_wrap(history: history));
      await tester.pumpAndSettle();
      expect(history.requestedPages, [1]);

      for (var i = 0; i < 6; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -2000));
        await tester.pump();
      }
      expect(history.requestedPages, [1, 2]);

      page2.complete();
      await tester.pumpAndSettle();
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .maxScrollExtent,
        greaterThan(0),
      );
      await tester.scrollUntilVisible(find.text('Server notification 40'), 500);
      expect(find.text('Server notification 40'), findsOneWidget);
      expect(history.requestedPages, [1, 2]);
    });

    testWidgets('a failed mark-read is shown above the still-visible list and '
        'the item stays unread', (tester) async {
      final history = FakeNotificationHistoryRemoteDataSource([item(1)])
        ..markReadError = const ServerException('Not found', statusCode: 404);
      await tester.pumpWidget(_wrap(history: history));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Server notification 1'));
      await tester.pumpAndSettle();

      expect(banner(), findsOneWidget);
      expect(find.text('Server notification 1'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('notification-unread-dot')),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();
      expect(banner(), findsNothing);
      expect(find.text('Server notification 1'), findsOneWidget);
    });

    testWidgets('a confirmed mark-read shows the item read', (tester) async {
      final history = FakeNotificationHistoryRemoteDataSource([item(1)]);
      await tester.pumpWidget(_wrap(history: history));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Server notification 1'));
      await tester.pumpAndSettle();

      expect(history.calls, ['read:1']);
      expect(
        find.byKey(const ValueKey('notification-unread-dot')),
        findsNothing,
      );
      expect(banner(), findsNothing);
    });

    testWidgets('a failed mark-all-read keeps items unread and shows the '
        'error', (tester) async {
      final history = FakeNotificationHistoryRemoteDataSource(
        [item(1), item(2)],
      )..markAllReadError = const ServerException('Slow down', statusCode: 429);
      await tester.pumpWidget(_wrap(history: history));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Mark all read'));
      await tester.pumpAndSettle();

      expect(banner(), findsOneWidget);
      expect(
        find.byKey(const ValueKey('notification-unread-dot')),
        findsNWidgets(2),
      );
    });

    testWidgets('a failed refresh keeps the list and shows the error', (
      tester,
    ) async {
      final history = FakeNotificationHistoryRemoteDataSource([item(1)]);
      await tester.pumpWidget(_wrap(history: history));
      await tester.pumpAndSettle();
      history.fetchPageError = const NetworkException(
        'Unable to reach the server.',
      );

      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(banner(), findsOneWidget);
      expect(find.text('Server notification 1'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('a failed load-more keeps the list, shows the error and can be '
        'tried again', (tester) async {
      final history = FakeNotificationHistoryRemoteDataSource([
        for (var i = 1; i <= 4; i++) item(i),
      ])..pageSize = 2;
      await tester.pumpWidget(_wrap(history: history));
      await tester.pumpAndSettle();
      history.fetchPageError = const NetworkException(
        'Unable to reach the server.',
      );

      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();

      expect(banner(), findsOneWidget);
      expect(find.text('Server notification 2'), findsOneWidget);
      expect(find.text('Load more'), findsOneWidget);

      history.fetchPageError = null;
      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();
      expect(find.text('Server notification 4'), findsOneWidget);
      expect(banner(), findsNothing);
    });

    testWidgets('the local (device-session) list has no refresh or load-more '
        'and makes no requests', (tester) async {
      await tester.pumpWidget(_wrap());
      _receive(tester, id: 'm1', type: 'family_invitation', title: 'Invite');
      await tester.pumpAndSettle();

      expect(find.byType(RefreshIndicator), findsNothing);
      expect(find.text('Load more'), findsNothing);
      expect(banner(), findsNothing);
    });
  });

  group('with a notification-list API (future)', () {
    testWidgets('shows a loader, then the server list with no local-only note '
        'or sample action', (tester) async {
      final gate = Completer<List<AppNotification>>();
      final history = FakeNotificationHistoryRemoteDataSource()
        ..fetchImpl = () => gate.future;
      await tester.pumpWidget(_wrap(history: history));
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('No notifications yet'), findsNothing);

      gate.complete([
        AppNotification(
          id: '7',
          category: AppNotificationCategory.familyMemberJoined,
          title: 'Ravi joined',
          message: 'Ravi joined The Smiths',
          receivedAt: DateTime.now(),
          isRead: true,
        ),
      ]);
      await tester.pumpAndSettle();

      expect(find.text('Ravi joined'), findsOneWidget);
      expect(find.textContaining('not synced with your account'), findsNothing);
      expect(
        find.byKey(const ValueKey('notification-unread-dot')),
        findsNothing,
      );
    });

    testWidgets('a failed load shows an error with Retry, not the empty '
        'state', (tester) async {
      final history = FakeNotificationHistoryRemoteDataSource()
        ..fetchImpl = () async =>
            throw const NetworkException('Unable to reach the server.');
      await tester.pumpWidget(_wrap(history: history));
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No notifications yet'), findsNothing);

      history.fetchImpl = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('No notifications yet'), findsOneWidget);
      expect(find.text('Show sample notifications'), findsNothing);
      expect(history.fetchCount, 2);
    });
  });

  testWidgets('small screen with large text does not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    for (var i = 0; i < 5; i++) {
      _receive(
        tester,
        id: 'm$i',
        type: 'family_invitation',
        title: 'Invite $i',
      );
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('list items announce unread and urgent state', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_wrap());
    _receive(tester, id: 'm2', type: 'sos_alert', title: 'SOS', body: 'Help');
    await tester.pumpAndSettle();

    expect(
      find.bySemanticsLabel(
        'Unread. Urgent. Emergency alert. SOS. Help. Just now',
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  test('relative timestamps', () {
    final now = DateTime(2026, 10, 12, 12);
    String at(Duration ago) =>
        formatNotificationTime(now.subtract(ago), now: now);

    expect(at(const Duration(seconds: 20)), 'Just now');
    expect(at(const Duration(minutes: 5)), '5 min ago');
    expect(at(const Duration(hours: 3)), '3 hr ago');
    expect(at(const Duration(hours: 30)), 'Yesterday');
    expect(at(const Duration(days: 4)), '8 Oct');
    expect(
      formatNotificationTime(DateTime(2025, 12, 31), now: now),
      '31 Dec 2025',
    );
  });

  group('real Family Invitation records from the inbox API', () {
    // Exactly the documented `GET /notifications` item (API_EXAMPLES-FCM),
    // through the real parser.
    AppNotification serverInvitation({String? readAt}) =>
        parseServerNotification({
          'id': 101,
          'type': 'family_invitation',
          'title': 'Family Invitation',
          'body': 'Asha invited you to join The Smiths.',
          'data': {'family_id': 12, 'invitation_id': 45},
          'read_at': readAt,
          'created_at': DateTime.now()
              .toUtc()
              .subtract(const Duration(minutes: 5))
              .toIso8601String(),
        });

    testWidgets("shows the backend's title, body, time and unread state", (
      tester,
    ) async {
      final history = FakeNotificationHistoryRemoteDataSource([
        serverInvitation(),
      ]);
      await tester.pumpWidget(_wrap(history: history));
      await tester.pumpAndSettle();

      expect(find.text('Family Invitation'), findsOneWidget);
      expect(find.text('Asha invited you to join The Smiths.'), findsOneWidget);
      expect(find.text('Family invitation · 5 min ago'), findsOneWidget);
      expect(find.text('1 unread'), findsOneWidget);
      // Server data: no device-session caveat, nothing labelled sample.
      expect(find.textContaining('not synced with your account'), findsNothing);
      expect(find.text('SAMPLE'), findsNothing);
    });

    testWidgets('tapping marks it read on the server and routes with its '
        'invitation_id', (tester) async {
      final taps = RecordingTapRouter();
      final history = FakeNotificationHistoryRemoteDataSource([
        serverInvitation(),
      ]);
      await tester.pumpWidget(_wrap(taps: taps, history: history));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(NotificationListItem));
      await tester.pumpAndSettle();

      expect(history.calls, ['read:101']);
      final payload = taps.taps.single;
      expect(payload.type, NotificationType.familyInvitation);
      expect(payload.data['invitation_id'], '45');
      expect(find.textContaining('unread'), findsNothing);
    });

    testWidgets('an already-read record shows no unread count', (tester) async {
      final history = FakeNotificationHistoryRemoteDataSource([
        serverInvitation(readAt: '2026-10-20T09:00:00Z'),
      ]);
      await tester.pumpWidget(_wrap(history: history));
      await tester.pumpAndSettle();

      expect(find.text('Family Invitation'), findsOneWidget);
      expect(find.textContaining('unread'), findsNothing);
      expect(find.text('Mark all read'), findsNothing);
    });

    testWidgets('an empty inbox is a genuine empty state', (tester) async {
      final history = FakeNotificationHistoryRemoteDataSource();
      await tester.pumpWidget(_wrap(history: history));
      await tester.pumpAndSettle();

      expect(history.fetchCount, 1);
      expect(find.text('No notifications yet'), findsOneWidget);
      expect(find.byType(NotificationListItem), findsNothing);
      expect(find.textContaining('unread'), findsNothing);
      expect(find.textContaining('not synced with your account'), findsNothing);
    });
  });
}
