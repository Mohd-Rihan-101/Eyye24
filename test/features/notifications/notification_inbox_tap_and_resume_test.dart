import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_providers.dart';
import 'package:eyye24_app/features/notifications/domain/app_notification.dart';
import 'package:eyye24_app/features/notifications/domain/notification_payload.dart';
import 'package:eyye24_app/features/notifications/presentation/notification_tap_router.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_center_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/notifications/presentation/widgets/inbox_resume_refresher.dart';
import 'package:eyye24_app/main.dart';

import '../../support/demo_test_doubles.dart';
import '../auth/test_doubles.dart';
import '../family/family_test_doubles.dart';
import 'notification_test_doubles.dart';
import '../../support/subscription_test_doubles.dart';

AppNotification _item(int id, {bool isRead = false}) => AppNotification(
  id: '$id',
  category: AppNotificationCategory.general,
  title: 'Notification $id',
  message: 'Body $id',
  receivedAt: DateTime.utc(2026, 10, 18).subtract(Duration(minutes: id)),
  isRead: isRead,
);

/// Mutable test clock behind [notificationClockProvider].
class _Clock {
  DateTime now = DateTime(2026, 10, 24, 12);
  DateTime call() => now;
}

/// A signed-in container whose inbox is [history] (null = inbox API off).
Future<ProviderContainer> _signedIn(
  FakeNotificationHistoryRemoteDataSource? history, {
  _Clock? clock,
}) async {
  final container = ProviderContainer(
    overrides: [
      ...activeSubscriptionOverrides,
      notificationHistoryRemoteDataSourceProvider.overrideWithValue(history),
      if (clock != null) notificationClockProvider.overrideWithValue(clock.call),
    ],
  );
  addTearDown(container.dispose);
  container.listen(notificationCenterProvider, (_, _) {});
  container
      .read(authSessionProvider.notifier)
      .setAuthenticated(user: testAuthUserComplete, isProfileComplete: true);
  await pumpEventQueue();
  return container;
}

NotificationCenterController _controller(ProviderContainer c) =>
    c.read(notificationCenterProvider.notifier);

NotificationCenterState _state(ProviderContainer c) =>
    c.read(notificationCenterProvider);

void main() {
  group('markReadFromNotificationTap', () {
    test('marks a record that is NOT loaded in the list, then reloads the '
        'list and unread count', () async {
      final history = FakeNotificationHistoryRemoteDataSource([_item(1)]);
      final c = await _signedIn(history);
      expect(history.fetchCount, 1);
      expect(_state(c).items.map((i) => i.id), ['1']);

      // The server now holds a newer, unloaded record 77; after the tap it
      // is read and the server reports one unread (record 1).
      history.items = [_item(77, isRead: true), _item(1)];
      await _controller(c).markReadFromNotificationTap('77');

      expect(history.calls, ['read:77']);
      expect(history.fetchCount, 2);
      expect(_state(c).items.map((i) => i.id), ['77', '1']);
      expect(_state(c).unreadCount, 1);
    });

    test('marks a loaded unread record and reloads', () async {
      final history = FakeNotificationHistoryRemoteDataSource([_item(1)]);
      final c = await _signedIn(history);

      history.items = [_item(1, isRead: true)];
      await _controller(c).markReadFromNotificationTap('1');

      expect(history.calls, ['read:1']);
      expect(_state(c).items.single.isRead, isTrue);
      expect(_state(c).unreadCount, 0);
    });

    test('a record already shown read makes no call and no reload', () async {
      final history = FakeNotificationHistoryRemoteDataSource([
        _item(1, isRead: true),
      ]);
      final c = await _signedIn(history);
      await _controller(c).markReadFromNotificationTap('1');
      expect(history.calls, isEmpty);
      expect(history.fetchCount, 1);
    });

    test('a record already being marked (a Notification Center tap) is not '
        'marked twice', () async {
      final history = FakeNotificationHistoryRemoteDataSource([_item(1)]);
      final c = await _signedIn(history);
      final gate = Completer<void>();
      history.markReadGate = gate.future;

      final centerTap = _controller(c).markRead('1');
      await _controller(c).markReadFromNotificationTap('1');
      gate.complete();
      await centerTap;

      expect(history.calls, ['read:1']);
      expect(_state(c).items.single.isRead, isTrue);
    });

    test('a failure is not shown as an error, and the list is still '
        'reloaded', () async {
      final history = FakeNotificationHistoryRemoteDataSource([_item(1)])
        ..markReadError = const ServerException('Not found.', statusCode: 404);
      final c = await _signedIn(history);

      await _controller(c).markReadFromNotificationTap('77');

      expect(history.calls, ['read:77']);
      expect(_state(c).error, isNull);
      expect(history.fetchCount, 2);
      expect(_state(c).items.single.isRead, isFalse);
    });

    test('inbox API off: nothing happens', () async {
      final c = await _signedIn(null);
      await _controller(c).markReadFromNotificationTap('77');
      expect(_state(c).source, NotificationHistorySource.deviceSession);
      expect(_state(c).items, isEmpty);
    });
  });

  group('refreshOnResume', () {
    test('reloads only once the throttle interval has passed since the last '
        'load', () async {
      final clock = _Clock();
      final history = FakeNotificationHistoryRemoteDataSource([_item(1)]);
      final c = await _signedIn(history, clock: clock);
      expect(history.fetchCount, 1);

      clock.now = clock.now.add(const Duration(seconds: 10));
      await _controller(c).refreshOnResume();
      expect(history.fetchCount, 1, reason: 'within 30 s of the first load');

      clock.now = clock.now.add(const Duration(seconds: 25));
      await _controller(c).refreshOnResume();
      expect(history.fetchCount, 2);

      // Any load restarts the interval, e.g. opening the Notification Center.
      clock.now = clock.now.add(const Duration(seconds: 40));
      await _controller(c).reloadOnOpen();
      expect(history.fetchCount, 3);
      clock.now = clock.now.add(const Duration(seconds: 5));
      await _controller(c).refreshOnResume();
      expect(history.fetchCount, 3);
    });

    test('picks up the new unread count', () async {
      final clock = _Clock();
      final history = FakeNotificationHistoryRemoteDataSource([_item(1)]);
      final c = await _signedIn(history, clock: clock);
      expect(_state(c).unreadCount, 1);

      history.items = [_item(2), _item(1)];
      clock.now = clock.now.add(
        NotificationCenterController.resumeRefreshInterval,
      );
      await _controller(c).refreshOnResume();
      expect(_state(c).unreadCount, 2);
    });

    test('never starts a second request while a load is running', () async {
      final clock = _Clock();
      final history = FakeNotificationHistoryRemoteDataSource([_item(1)]);
      final c = await _signedIn(history, clock: clock);

      final gate = Completer<void>();
      history.gate = (_) => gate.future;
      clock.now = clock.now.add(const Duration(minutes: 5));
      final pending = _controller(c).load();
      clock.now = clock.now.add(const Duration(minutes: 5));
      await _controller(c).refreshOnResume();
      expect(history.fetchCount, 2);
      gate.complete();
      await pending;
    });

    test('inbox API off: nothing is requested', () async {
      final clock = _Clock();
      final c = await _signedIn(null, clock: clock);
      clock.now = clock.now.add(const Duration(hours: 1));
      await _controller(c).refreshOnResume();
      expect(_state(c).source, NotificationHistorySource.deviceSession);
    });

    testWidgets('InboxResumeRefresher calls it when the app resumes', (
      tester,
    ) async {
      final clock = _Clock();
      final history = FakeNotificationHistoryRemoteDataSource([_item(1)]);
      final container = ProviderContainer(
        overrides: [
          ...activeSubscriptionOverrides,
          notificationHistoryRemoteDataSourceProvider.overrideWithValue(
            history,
          ),
          notificationClockProvider.overrideWithValue(clock.call),
        ],
      );
      addTearDown(container.dispose);
      container.listen(notificationCenterProvider, (_, _) {});
      container
          .read(authSessionProvider.notifier)
          .setAuthenticated(user: testAuthUserComplete, isProfileComplete: true);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const InboxResumeRefresher(child: SizedBox()),
        ),
      );
      container.read(notificationCenterProvider); // build for the new user
      await tester.pump();
      await tester.pump();
      expect(history.fetchCount, 1);

      Future<void> backgroundAndResume() async {
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pump();
      }

      clock.now = clock.now.add(const Duration(seconds: 5));
      await backgroundAndResume();
      expect(history.fetchCount, 1, reason: 'throttled');

      clock.now = clock.now.add(const Duration(seconds: 31));
      await backgroundAndResume();
      expect(history.fetchCount, 2);

      // Let any framework timers started by the lifecycle changes finish.
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('tapped system notification (real app and router)', () {
    Future<ProviderContainer> signedInApp(
      WidgetTester tester, {
      FakeNotificationHistoryRemoteDataSource? history,
      RecordingInterceptor? recorder,
    }) async {
      final container = ProviderContainer(
        overrides: [
          ...activeSubscriptionOverrides,
          authRemoteDataSourceProvider.overrideWithValue(
            FakeAuthRemoteDataSource()
              ..fetchMeImpl = () async => const MeResult(
                user: testAuthUserComplete,
                isProfileComplete: true,
              ),
          ),
          authLocalStorageProvider.overrideWithValue(
            FakeAuthLocalStorage()..token = 'stored-token',
          ),
          familyRemoteDataSourceProvider.overrideWithValue(
            FakeFamilyRemoteDataSource(),
          ),
          if (history != null)
            notificationHistoryRemoteDataSourceProvider.overrideWithValue(
              history,
            ),
          if (recorder != null) recordApiCalls(recorder),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const EyyeApp()),
      );
      await tester.pump(const Duration(milliseconds: 2300));
      await tester.pumpAndSettle();
      return container;
    }

    Future<void> tap(
      WidgetTester tester,
      ProviderContainer container,
      Map<String, dynamic> data,
    ) async {
      container
          .read(notificationTapRouterProvider)
          .handleTap(NotificationPayload.fromData(data));
      await tester.pumpAndSettle();
    }

    testWidgets('a valid notification_id marks that inbox record read', (
      tester,
    ) async {
      final history = FakeNotificationHistoryRemoteDataSource([_item(1)]);
      final container = await signedInApp(tester, history: history);
      final loadsBefore = history.fetchCount;

      await tap(tester, container, {
        'type': 'family_invitation',
        'notification_id': '9001',
      });

      expect(history.calls, ['read:9001']);
      expect(history.fetchCount, greaterThan(loadsBefore));
    });

    testWidgets('invalid notification_ids are ignored: nothing is marked', (
      tester,
    ) async {
      final history = FakeNotificationHistoryRemoteDataSource([_item(1)]);
      final container = await signedInApp(tester, history: history);

      for (final invalid in [
        '',
        '0',
        '-5',
        '+5',
        '07',
        '12a',
        '1.5',
        ' 9',
        '9/read',
        '1234567890123456789', // 19 digits
      ]) {
        await tap(tester, container, {
          'type': 'family_invitation',
          'notification_id': invalid,
        });
      }
      // And a push without one.
      await tap(tester, container, {'type': 'family_invitation'});

      expect(history.calls, isEmpty);
    });

    testWidgets('a push addressed to another user marks nothing', (
      tester,
    ) async {
      final history = FakeNotificationHistoryRemoteDataSource([_item(1)]);
      final container = await signedInApp(tester, history: history);

      await tap(tester, container, {
        'type': 'family_invitation',
        'notification_id': '9001',
        'recipient_user_id': '999',
      });

      expect(history.calls, isEmpty);
    });

    testWidgets('inbox API off (the default): a valid id sends no request', (
      tester,
    ) async {
      final recorder = RecordingInterceptor();
      final container = await signedInApp(tester, recorder: recorder);

      await tap(tester, container, {
        'type': 'family_invitation',
        'notification_id': '9001',
      });

      expect(
        recorder.requests.where((r) => r.contains('/notifications')),
        isEmpty,
      );
    });
  });
}
