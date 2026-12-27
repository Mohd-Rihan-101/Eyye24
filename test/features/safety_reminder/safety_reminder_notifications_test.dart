import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/family/presentation/screens/family_dashboard_screen.dart';
import 'package:eyye24_app/features/notifications/domain/app_notification.dart';
import 'package:eyye24_app/features/notifications/domain/notification_payload.dart';
import 'package:eyye24_app/features/notifications/domain/push_message.dart';
import 'package:eyye24_app/features/notifications/presentation/notification_tap_router.dart';
import 'package:eyye24_app/features/notifications/presentation/widgets/notification_list_item.dart';

import '../family/family_test_doubles.dart';

/// The documented payloads (SAFETY-REMINDER-APIs.txt, NOTIFICATIONS).
const _due = {
  'type': 'safety_reminder_due',
  'notification_id': '501',
  'recipient_user_id': '10',
  'due_at': '2026-12-21T22:00:00.000000Z',
};

const _ring = {
  'type': 'safety_checkin_ring',
  'notification_id': '503',
  'recipient_user_id': '10',
  'due_at': '2026-12-21T22:00:00.000000Z',
};

const _missed = {
  'type': 'safety_check_missed',
  'notification_id': '502',
  'recipient_user_id': '11',
  'family_id': '12',
  'subject_user_id': '10',
  'due_at': '2026-12-21T22:00:00.000000Z',
  'location_shared': 'true',
  // Records from before 2026-12-27 still hold coordinates.
  'latitude': '28.6139',
  'longitude': '77.209',
  'location_recorded_at': '2026-12-21T21:30:00.000000Z',
};

NotificationDestination _destination(Map<String, String> data) =>
    resolveNotificationDestination(
      NotificationPayload.fromData(data),
      sosApiEnabled: false,
    );

void main() {
  test('the wire types parse exactly, nothing looser', () {
    expect(
      NotificationType.fromWire('safety_checkin_ring'),
      NotificationType.safetyCheckInRing,
    );
    expect(
      NotificationType.fromWire('safety_reminder_due'),
      NotificationType.safetyReminderDue,
    );
    expect(
      NotificationType.fromWire('safety_check_missed'),
      NotificationType.safetyCheckMissed,
    );
    for (final other in [
      'SAFETY_REMINDER_DUE',
      'safety_reminder',
      'safety_checkin_missed',
      'safety_check_missed ',
    ]) {
      expect(
        NotificationType.fromWire(other),
        NotificationType.unknown,
        reason: other,
      );
    }
    final payload = NotificationPayload.fromData(_missed);
    expect(payload.recipientUserId, 11);
  });

  test('inbox categories', () {
    expect(
      AppNotificationCategory.fromType(NotificationType.safetyCheckInRing),
      AppNotificationCategory.safetyReminder,
    );
    expect(
      AppNotificationCategory.fromType(NotificationType.safetyReminderDue),
      AppNotificationCategory.safetyReminder,
    );
    expect(
      AppNotificationCategory.fromType(NotificationType.safetyCheckMissed),
      AppNotificationCategory.safetyCheckMissed,
    );
    // Not styled as an SOS (no SOS status lookups or URGENT tag).
    expect(AppNotificationCategory.safetyCheckMissed.isUrgent, isFalse);
  });

  group('tap destination', () {
    test(
      'safety_reminder_due: Home with the Safety Reminder screen on top',
      () {
        expect(_destination(_due), (
          route: RoutePaths.home,
          pushed: RoutePaths.safetyReminder,
        ));
      },
    );

    test('safety_checkin_ring: the same screen as the reminder', () {
      expect(_destination(_ring), _destination(_due));
    });

    test('safety_check_missed: Safe Circle with that circle on top, '
        'pointing out the member', () {
      final destination = _destination(_missed);
      expect(destination.route, RoutePaths.safeCircle);
      expect(
        destination.pushed,
        '/family/dashboard?family_id=12&missed_user_id=10',
      );
      // The payload coordinates never reach the route.
      expect(destination.pushed, isNot(contains('28.6')));
    });

    test('safety_check_missed with a bad family_id: Safe Circle alone', () {
      for (final bad in ['', '0', '-1', '12/../3', 'abc']) {
        expect(_destination({..._missed, 'family_id': bad}), (
          route: RoutePaths.safeCircle,
          pushed: null,
        ), reason: bad);
      }
      final noFamily = {..._missed}..remove('family_id');
      expect(_destination(noFamily), (
        route: RoutePaths.safeCircle,
        pushed: null,
      ));
    });

    test('safety_check_missed with a bad subject_user_id: the circle, no '
        'pointer', () {
      expect(
        _destination({..._missed, 'subject_user_id': '10 OR 1=1'}).pushed,
        RoutePaths.familyDashboardFor('12'),
      );
      expect(
        RoutePaths.familyDashboardFor('12'),
        '/family/dashboard?family_id=12',
      );
    });
  });

  testWidgets('inbox row for a missed check-in', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: NotificationListItem(
            notification: AppNotification(
              id: '502',
              category: AppNotificationCategory.safetyCheckMissed,
              title: 'Missed safety check-in',
              message: 'Rahul has not checked in. Location not shared.',
              receivedAt: DateTime.now(),
              payload: NotificationPayload.fromData(_missed),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Missed safety check-in'), findsOneWidget);
    expect(find.textContaining('Missed check-in ·'), findsOneWidget);
    expect(find.text('URGENT'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('a foreground push message keeps its notification block', () {
    // The general channel (eyye24_general) is what the backend sends for
    // these types; the app creates it at start-up.
    expect(AppNotificationChannel.general.id, 'eyye24_general');
    const message = PushMessage(
      title: 'Safety check-in',
      body: 'Tap to let your Safe Circle know you are safe.',
      data: _due,
    );
    expect(message.hasNotification, isTrue);
  });

  group('Safe Circle dashboard from a missed check-in', () {
    Future<void> pump(WidgetTester tester, String? missedUserId) async {
      final remote = FakeFamilyRemoteDataSource(const [
        FamilyGroup(id: '12', name: 'Verma Family'),
      ]);
      remote.membersByFamily['12'] = const [
        FamilyMember(id: '55', displayName: 'Rahul Verma', userId: '10'),
        FamilyMember(id: '56', displayName: 'Asha Verma', userId: '1'),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: familyTestOverrides(remote),
          child: MaterialApp(
            theme: AppTheme.light,
            home: FamilyDashboardScreen(
              familyId: '12',
              missedCheckInUserId: missedUserId,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('names the member from the loaded members list', (
      tester,
    ) async {
      await pump(tester, '10');
      expect(
        find.textContaining('Rahul Verma missed a safety check-in'),
        findsOneWidget,
      );
    });

    testWidgets('a member not in the list gets a generic line', (tester) async {
      await pump(tester, '999');
      expect(
        find.textContaining('A member of this Safe Circle missed'),
        findsOneWidget,
      );
    });

    testWidgets('no notice without a missed check-in', (tester) async {
      await pump(tester, null);
      expect(find.textContaining('missed a safety check-in'), findsNothing);
    });
  });
}
