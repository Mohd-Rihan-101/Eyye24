import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/app_router.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_providers.dart';
import 'package:eyye24_app/features/notifications/domain/notification_payload.dart';
import 'package:eyye24_app/features/notifications/domain/push_message.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_center_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/screens/notification_center_screen.dart';
import 'package:eyye24_app/features/notifications/presentation/widgets/notification_list_item.dart';
import 'package:eyye24_app/features/sos/domain/sos_alert.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';
import 'package:eyye24_app/main.dart';

import '../auth/test_doubles.dart';
import '../family/family_test_doubles.dart';
import '../sos/sos_test_doubles.dart';
import '../../support/container_owner.dart';
import '../../support/subscription_test_doubles.dart';

/// Tapping a card in the Notification Center, through the REAL router and
/// tap router (the screen test records taps instead). Covers what a card tap
/// is meant to do: always mark the entry read, and navigate only when the
/// payload's type has a screen other than Home.
Future<ProviderContainer> _openNotificationCenter(
  WidgetTester tester, {
  FakeSosRemoteDataSource? sos,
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
      // EYYE24_SOS_API on only when a fake SOS API is given.
      sosApiEnabledProvider.overrideWithValue(sos != null),
      sosRemoteDataSourceProvider.overrideWithValue(sos),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    ContainerOwner(container: container, child: const EyyeApp()),
  );
  await tester.pump(const Duration(milliseconds: 2300)); // Splash
  await tester.pumpAndSettle();
  container.read(goRouterProvider).push(RoutePaths.notifications);
  await tester.pumpAndSettle();
  return container;
}

void _receive(ProviderContainer container, Map<String, dynamic> data) {
  container
      .read(notificationCenterProvider.notifier)
      .addFromPush(
        PushMessage(messageId: 'm-${data['type']}', title: 'Test', data: data),
        NotificationPayload.fromData(data),
      );
}

/// The route actually on top. A `push`ed route (how the bell opens the
/// Notification Center) is not reflected in `currentConfiguration.uri`, so
/// read the last match instead.
String _location(ProviderContainer container) => container
    .read(goRouterProvider)
    .routerDelegate
    .currentConfiguration
    .last
    .matchedLocation;

void main() {
  testWidgets('the top bar action opens Active SOS through the real router', (
    tester,
  ) async {
    final container = await _openNotificationCenter(
      tester,
      sos: FakeSosRemoteDataSource(),
    );
    await tester.tap(find.byTooltip('Active SOS'));
    await tester.pumpAndSettle();
    expect(_location(container), RoutePaths.sosActive);
    expect(find.text('No active SOS in your circles'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'a family_invitation card opens Pending Invitations and is marked read',
    (tester) async {
      final container = await _openNotificationCenter(tester);
      _receive(container, {'type': 'family_invitation'});
      await tester.pumpAndSettle();
      expect(find.text('Family invitation · Just now'), findsOneWidget);

      await tester.tap(find.byType(NotificationListItem));
      await tester.pumpAndSettle();

      expect(_location(container), RoutePaths.familyInvitations);
      expect(container.read(notificationCenterProvider).unreadCount, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final data in <Map<String, dynamic>>[
    {'type': 'sos_alert'},
    // Flag off (the default): even a complete SOS payload stays on the list.
    {'type': 'sos', 'sos_id': '501', 'family_id': '12'},
    {'type': 'something_new'},
    {}, // no custom data at all, e.g. a console message without `type`
  ]) {
    testWidgets(
      'a card whose type resolves to Home (${data['type'] ?? 'no '
              'type'}) is marked read and deliberately stays on the list',
      (tester) async {
        final container = await _openNotificationCenter(tester);
        _receive(container, data);
        await tester.pumpAndSettle();

        await tester.tap(find.byType(NotificationListItem));
        await tester.pumpAndSettle();

        expect(_location(container), RoutePaths.notifications);
        expect(find.byType(NotificationCenterScreen), findsOneWidget);
        expect(container.read(notificationCenterProvider).unreadCount, 0);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('without a `type`, the card is labelled as a plain '
      'Notification — the visible sign that the custom data did not arrive', (
    tester,
  ) async {
    final container = await _openNotificationCenter(tester);
    _receive(container, {});
    await tester.pumpAndSettle();

    expect(find.text('Notification · Just now'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('flag on: an SOS card with valid ids opens that alert and is '
      'marked read', (tester) async {
    final sos = FakeSosRemoteDataSource()
      ..details = sosTestAlert(familyId: '12', triggeredBy: '7');
    final container = await _openNotificationCenter(tester, sos: sos);
    _receive(container, {'type': 'sos', 'sos_id': '501', 'family_id': '12'});
    await tester.pumpAndSettle();
    expect(find.text('Emergency alert · Just now'), findsOneWidget);

    await tester.tap(find.byType(NotificationListItem));
    await tester.pumpAndSettle();

    expect(_location(container), '/sos/alerts/12/501');
    expect(sos.detailCalls, ['501']);
    expect(container.read(notificationCenterProvider).unreadCount, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('flag on: an SOS card without valid ids stays on the list and '
      'loads nothing', (tester) async {
    final sos = FakeSosRemoteDataSource();
    final container = await _openNotificationCenter(tester, sos: sos);
    _receive(container, {'type': 'sos', 'sos_id': '0', 'family_id': '12'});
    await tester.pumpAndSettle();

    await tester.tap(find.byType(NotificationListItem));
    await tester.pumpAndSettle();

    expect(_location(container), RoutePaths.notifications);
    expect(sos.detailCalls, isEmpty);
    expect(container.read(notificationCenterProvider).unreadCount, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('SOS update cards', () {
    Future<ProviderContainer> tapCard(
      WidgetTester tester,
      FakeSosRemoteDataSource sos,
      String type, {
      String sosId = '501',
    }) async {
      final container = await _openNotificationCenter(tester, sos: sos);
      _receive(container, {'type': type, 'sos_id': sosId, 'family_id': '12'});
      await tester.pumpAndSettle();
      expect(find.text('SOS update · Just now'), findsOneWidget);
      await tester.tap(find.byType(NotificationListItem));
      await tester.pumpAndSettle();
      expect(container.read(notificationCenterProvider).unreadCount, 0);
      return container;
    }

    testWidgets('sos_resolved opens the resolved alert, with no actions', (
      tester,
    ) async {
      final sos = FakeSosRemoteDataSource()
        ..details = sosTestAlert(
          familyId: '12',
          triggeredBy: '7',
          status: SosStatus.resolved,
        );
      final container = await tapCard(tester, sos, 'sos_resolved');

      expect(_location(container), '/sos/alerts/12/501');
      expect(find.text('This SOS has been resolved.'), findsOneWidget);
      expect(find.text('Acknowledge'), findsNothing);
      expect(sos.acknowledgeCalls, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('sos_acknowledged opens the sender\'s own, still active '
        'alert', (tester) async {
      final sos = FakeSosRemoteDataSource()
        ..details = sosTestAlert(familyId: '12');
      final container = await tapCard(tester, sos, 'sos_acknowledged');

      expect(_location(container), '/sos/alerts/12/501');
      expect(find.text('This SOS is active.'), findsOneWidget);
      expect(find.text("I'm Safe — Resolve"), findsOneWidget);
      expect(sos.resolveCalls, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final (error, message) in const [
      (
        UnauthorizedException('no', statusCode: 403),
        "You don't have permission to do this for this Safe Circle.",
      ),
      (
        ServerException('gone', statusCode: 404),
        'This SOS alert could not be found.',
      ),
    ]) {
      testWidgets('an alert the user can no longer open: "$message" with '
          'Retry', (tester) async {
        final sos = FakeSosRemoteDataSource()..detailsError = error;
        final container = await tapCard(tester, sos, 'sos_resolved');

        expect(_location(container), '/sos/alerts/12/501');
        expect(find.text(message), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    for (final type in ['sos_resolved', 'sos_acknowledged']) {
      testWidgets('$type with an invalid id is marked read and stays on the '
          'list', (tester) async {
        final sos = FakeSosRemoteDataSource();
        final container = await tapCard(tester, sos, type, sosId: '0');

        expect(_location(container), RoutePaths.notifications);
        expect(sos.detailCalls, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });
}
