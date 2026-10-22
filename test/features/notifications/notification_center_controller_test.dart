import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/notifications/domain/app_notification.dart';
import 'package:eyye24_app/features/notifications/domain/notification_payload.dart';
import 'package:eyye24_app/features/notifications/domain/push_message.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_center_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';

import '../auth/test_doubles.dart';
import 'notification_test_doubles.dart';

AppNotification _item(int id, {bool isRead = false}) => AppNotification(
  id: '$id',
  category: AppNotificationCategory.general,
  title: 'Notification $id',
  message: 'Body $id',
  receivedAt: DateTime.utc(2026, 10, 18).subtract(Duration(minutes: id)),
  isRead: isRead,
);

/// A signed-in container whose inbox is [history] (null = no inbox API).
Future<ProviderContainer> _signedIn(
  FakeNotificationHistoryRemoteDataSource? history, {
  AuthUser user = testAuthUserComplete,
}) async {
  final container = ProviderContainer(
    overrides: [
      notificationHistoryRemoteDataSourceProvider.overrideWithValue(history),
    ],
  );
  addTearDown(container.dispose);
  container.listen(notificationCenterProvider, (_, _) {});
  container
      .read(authSessionProvider.notifier)
      .setAuthenticated(user: user, isProfileComplete: true);
  await pumpEventQueue();
  return container;
}

NotificationCenterController _controller(ProviderContainer c) =>
    c.read(notificationCenterProvider.notifier);

NotificationCenterState _state(ProviderContainer c) =>
    c.read(notificationCenterProvider);

void main() {
  test(
    'without the inbox API nothing is loaded and the list is local',
    () async {
      final c = await _signedIn(null);
      expect(_state(c).source, NotificationHistorySource.deviceSession);
      expect(_state(c).items, isEmpty);
      await _controller(c).reloadOnOpen(); // no-op, nothing to reload
      expect(_state(c).source, NotificationHistorySource.deviceSession);
    },
  );

  test('reloadOnOpen reloads an idle server list but never adds a second '
      'request to one already loading', () async {
    final history = FakeNotificationHistoryRemoteDataSource([_item(1)]);
    final c = await _signedIn(history);
    expect(history.fetchCount, 1);

    await _controller(c).reloadOnOpen();
    expect(history.fetchCount, 2);

    final gate = Completer<void>();
    history.gate = (_) => gate.future;
    final pending = _controller(c).load();
    await _controller(c).reloadOnOpen();
    expect(history.fetchCount, 3);
    gate.complete();
    await pending;
  });

  test('dismissError clears only the error', () async {
    final history = FakeNotificationHistoryRemoteDataSource([_item(1)])
      ..markReadError = const NetworkException('offline');
    final c = await _signedIn(history);
    await _controller(c).markRead('1');
    expect(_state(c).error, isNotNull);

    _controller(c).dismissError();
    expect(_state(c).error, isNull);
    expect(_state(c).items.single.isRead, isFalse);
  });

  group('server inbox', () {
    test('loads page 1 and the server unread count (which covers unloaded '
        'pages)', () async {
      final history =
          FakeNotificationHistoryRemoteDataSource([
              for (var i = 1; i <= 5; i++) _item(i),
            ])
            ..pageSize = 2
            ..unreadCount = 42;
      final c = await _signedIn(history);

      expect(history.requestedPages, [1]);
      expect(_state(c).source, NotificationHistorySource.server);
      expect(_state(c).items.map((i) => i.id), ['1', '2']);
      expect(_state(c).hasMore, isTrue);
      expect(_state(c).unreadCount, 42);
    });

    test('loadMore appends the next pages until last_page', () async {
      final history = FakeNotificationHistoryRemoteDataSource([
        for (var i = 1; i <= 5; i++) _item(i),
      ])..pageSize = 2;
      final c = await _signedIn(history);

      await _controller(c).loadMore();
      await _controller(c).loadMore();
      await _controller(c).loadMore(); // nothing left

      expect(history.requestedPages, [1, 2, 3]);
      expect(_state(c).items.map((i) => i.id), ['1', '2', '3', '4', '5']);
      expect(_state(c).hasMore, isFalse);
    });

    test('loadMore skips an item repeated across shifted pages', () async {
      final history = FakeNotificationHistoryRemoteDataSource([
        _item(1),
        _item(2),
        _item(2),
        _item(3),
      ])..pageSize = 2;
      final c = await _signedIn(history);
      await _controller(c).loadMore();

      expect(_state(c).items.map((i) => i.id), ['1', '2', '3']);
    });

    test(
      'a failed loadMore keeps the loaded items and reports an error',
      () async {
        final history = FakeNotificationHistoryRemoteDataSource([
          for (var i = 1; i <= 4; i++) _item(i),
        ])..pageSize = 2;
        final c = await _signedIn(history);
        history.fetchPageError = const NetworkException('offline');

        await _controller(c).loadMore();

        expect(_state(c).items, hasLength(2));
        expect(_state(c).error, isNotNull);
        expect(_state(c).isLoadingMore, isFalse);
        expect(_state(c).hasMore, isTrue);
      },
    );

    test('regression: a loadMore answered after a reload is discarded, not '
        'appended to the new first page', () async {
      final history = FakeNotificationHistoryRemoteDataSource([
        for (var i = 1; i <= 6; i++) _item(i),
      ])..pageSize = 2;
      final c = await _signedIn(history);
      final page2 = Completer<void>();
      history.gate = (page) => page == 2 ? page2.future : null;

      final more = _controller(c).loadMore(); // waits for page 2
      history.items = [_item(0), for (var i = 1; i <= 6; i++) _item(i)];
      await _controller(c).load(); // e.g. a foreground push reloads
      page2.complete();
      await more;

      expect(_state(c).items.map((i) => i.id), ['0', '1']);
      expect(_state(c).currentPage, 1);
      expect(_state(c).isLoadingMore, isFalse);
      history.gate = null;
      await _controller(c).loadMore();
      expect(history.requestedPages.last, 2);
      expect(_state(c).items.map((i) => i.id), ['0', '1', '2', '3']);
    });

    test('regression: of two overlapping reloads, the older response never '
        'overwrites the newer one', () async {
      final history = FakeNotificationHistoryRemoteDataSource([_item(1)]);
      final c = await _signedIn(history);
      final slow = Completer<void>();
      var calls = 0;
      history.gate = (page) => ++calls == 1 ? slow.future : null;

      final first = _controller(c).load(); // old snapshot, held open
      history.items = [_item(0), _item(1)];
      await _controller(c).load(); // newer, answers first
      slow.complete();
      await first;

      expect(_state(c).items.map((i) => i.id), ['0', '1']);
    });

    test('a loadMore discarded by a reload that fails does not leave '
        'pagination stuck', () async {
      final history = FakeNotificationHistoryRemoteDataSource([
        for (var i = 1; i <= 4; i++) _item(i),
      ])..pageSize = 2;
      final c = await _signedIn(history);
      final page2 = Completer<void>();
      history.gate = (page) => page == 2 ? page2.future : null;

      final more = _controller(c).loadMore();
      history
        ..gate = null
        ..fetchPageError = const NetworkException('offline');
      await _controller(c).load();
      page2.complete();
      await more;

      expect(_state(c).isLoadingMore, isFalse);
      expect(_state(c).items, hasLength(2));
      history.fetchPageError = null;
      await _controller(c).loadMore();
      expect(_state(c).items, hasLength(4));
    });

    test('a failed unread-count call still shows the list; the badge falls '
        'back to the loaded items', () async {
      final history = FakeNotificationHistoryRemoteDataSource([
        _item(1),
        _item(2, isRead: true),
      ])..unreadCountError = const ServerException('boom', statusCode: 500);
      final c = await _signedIn(history);

      expect(_state(c).items, hasLength(2));
      expect(_state(c).error, isNull);
      expect(_state(c).unreadCount, 1);
    });

    test(
      'markRead is sent to the server first and decrements the count',
      () async {
        final history = FakeNotificationHistoryRemoteDataSource([
          _item(1),
          _item(2),
        ])..unreadCount = 9;
        final c = await _signedIn(history);

        await _controller(c).markRead('1');

        expect(history.calls, ['read:1']);
        expect(_state(c).items.first.isRead, isTrue);
        expect(_state(c).unreadCount, 8);
      },
    );

    test('a failed markRead leaves the item unread and reports it', () async {
      final history = FakeNotificationHistoryRemoteDataSource([_item(1)])
        ..markReadError = const ServerException('Not found', statusCode: 404);
      final c = await _signedIn(history);

      await _controller(c).markRead('1');

      expect(_state(c).items.single.isRead, isFalse);
      expect(_state(c).unreadCount, 1);
      expect(_state(c).error, isNotNull);
    });

    test('markRead on an already-read item makes no call', () async {
      final history = FakeNotificationHistoryRemoteDataSource([
        _item(1, isRead: true),
      ]);
      final c = await _signedIn(history);
      await _controller(c).markRead('1');
      expect(history.calls, isEmpty);
    });

    test('markAllRead uses read-all and zeroes the server count', () async {
      final history = FakeNotificationHistoryRemoteDataSource([
        _item(1),
        _item(2),
      ])..unreadCount = 30;
      final c = await _signedIn(history);

      await _controller(c).markAllRead();

      expect(history.calls, ['read-all']);
      expect(_state(c).items.every((i) => i.isRead), isTrue);
      expect(_state(c).unreadCount, 0);
    });

    test('a failed markAllRead changes nothing locally', () async {
      final history = FakeNotificationHistoryRemoteDataSource(
        [_item(1)],
      )..markAllReadError = const ServerException('Slow down', statusCode: 429);
      final c = await _signedIn(history);

      await _controller(c).markAllRead();

      expect(_state(c).items.single.isRead, isFalse);
      expect(_state(c).error, isNotNull);
    });

    test('a foreground push reloads from the server instead of adding a '
        'local duplicate', () async {
      final history = FakeNotificationHistoryRemoteDataSource([_item(1)]);
      final c = await _signedIn(history);
      history.items = [_item(0), _item(1)];

      const data = {'type': 'family_invitation'};
      _controller(c).addFromPush(
        const PushMessage(messageId: 'fcm-1', title: 'Hi', data: data),
        NotificationPayload.fromData(data),
      );
      await pumpEventQueue();

      expect(history.fetchCount, 2);
      expect(_state(c).items.map((i) => i.id), ['0', '1']);
      expect(_state(c).items.any((i) => i.id == 'fcm-1'), isFalse);
    });

    test('a 401 on load shows an error, never an empty "no notifications" '
        'list', () async {
      final history = FakeNotificationHistoryRemoteDataSource()
        ..fetchPageError = const UnauthorizedException(
          'Unauthenticated.',
          statusCode: 401,
        );
      final c = await _signedIn(history);

      expect(_state(c).error, isNotNull);
      expect(_state(c).isLoading, isFalse);
    });

    test('another account starts from its own server list', () async {
      final history = FakeNotificationHistoryRemoteDataSource([_item(1)]);
      final c = await _signedIn(history);
      expect(_state(c).items, hasLength(1));

      history.items = [_item(7)];
      c
          .read(authSessionProvider.notifier)
          .setAuthenticated(
            user: const AuthUser(id: 2, mobile: '+919000000002', name: 'Ravi'),
            isProfileComplete: true,
          );
      await pumpEventQueue();

      expect(_state(c).items.map((i) => i.id), ['7']);
    });
  });
}
