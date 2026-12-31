import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/router/app_router.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/family/domain/family_invitation.dart';
import 'package:eyye24_app/features/family/presentation/providers/family_providers.dart';
import 'package:eyye24_app/features/notifications/domain/push_message.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/push_notification_controller.dart';
import 'package:eyye24_app/features/sos/domain/sos_alert.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';
import 'package:eyye24_app/main.dart';

import '../auth/test_doubles.dart';
import '../family/family_test_doubles.dart';
import '../sos/sos_test_doubles.dart';
import 'notification_test_doubles.dart';
import '../../support/container_owner.dart';
import '../../support/subscription_test_doubles.dart';

/// System-notification taps end to end, as `main()` wires them: the push
/// controller started before the first frame, the REAL router and
/// NotificationTapRouter — only FCM, the local-notification plugin and the
/// network are faked.
///
///  * background: the Activity still exists, so the plugin delivers the tap
///    as `onMessageOpenedApp`;
///  * terminated: the tap launches the app, so it arrives through
///    `getInitialMessage()` while Splash is restoring the session.
class _App {
  _App({this.sosApi = false});

  /// EYYE24_SOS_API for this run; the SOS API itself is always a fake.
  final bool sosApi;
  final sos = FakeSosRemoteDataSource();
  final family = FakeFamilyRemoteDataSource();
  final messaging = FakePushMessagingClient();
  late final ProviderContainer container;

  Future<void> launch(WidgetTester tester) async {
    container = ProviderContainer(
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
        familyRemoteDataSourceProvider.overrideWithValue(family),
        pushMessagingClientProvider.overrideWithValue(messaging),
        localNotificationPresenterProvider.overrideWithValue(
          FakeLocalNotificationPresenter(),
        ),
        deviceTokenRemoteDataSourceProvider.overrideWithValue(null),
        sosApiEnabledProvider.overrideWithValue(sosApi),
        sosRemoteDataSourceProvider.overrideWithValue(sosApi ? sos : null),
      ],
    );
    addTearDown(container.dispose);
    // Same order as main(): start push handling, then the first frame.
    await container.read(pushNotificationControllerProvider.notifier).start();
    await tester.pumpWidget(
      ContainerOwner(container: container, child: const EyyeApp()),
    );
  }

  Future<void> finishSplash(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 2300));
    await tester.pumpAndSettle();
  }

  /// Safe Circle is underneath: Back from the pushed screen lands there.
  Future<void> expectSafeCircleBelow(WidgetTester tester) async {
    container.read(goRouterProvider).pop();
    await tester.pumpAndSettle();
    expect(location, RoutePaths.safeCircle);
  }

  /// The route actually on top (a `push`ed route is not in `uri`).
  String get location => container
      .read(goRouterProvider)
      .routerDelegate
      .currentConfiguration
      .last
      .matchedLocation;
}

const _invitation = PushMessage(
  messageId: 'fcm-1',
  title: 'Family invitation',
  body: 'You were invited',
  data: {'type': 'family_invitation', 'invitation_id': '81'},
);

void main() {
  group('background (onMessageOpenedApp)', () {
    testWidgets('family_invitation from Home opens Pending Invitations over '
        'Safe Circle, loaded from the API with that invitation highlighted', (
      tester,
    ) async {
      final app = _App();
      app.family.invitations.add(
        const FamilyInvitation(id: '81', familyName: 'The Guptas'),
      );
      await app.launch(tester);
      await app.finishSplash(tester);
      expect(app.location, RoutePaths.home);

      app.messaging.emitOpened(_invitation);
      await tester.pumpAndSettle();

      expect(app.location, RoutePaths.familyInvitations);
      expect(app.family.fetchInvitationsCount, 1);
      expect(find.text('The Guptas'), findsOneWidget);
      expect(find.text('From your notification'), findsOneWidget);
      await app.expectSafeCircleBelow(tester);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('family_invitation from a pushed screen opens Pending '
        'Invitations over Safe Circle', (tester) async {
      final app = _App();
      await app.launch(tester);
      await app.finishSplash(tester);
      app.container.read(goRouterProvider).push(RoutePaths.notifications);
      await tester.pumpAndSettle();
      expect(app.location, RoutePaths.notifications);

      app.messaging.emitOpened(_invitation);
      await tester.pumpAndSettle();

      expect(app.location, RoutePaths.familyInvitations);
      await app.expectSafeCircleBelow(tester);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('family_invitation without a valid invitation_id opens the '
        'list with no highlight', (tester) async {
      final app = _App();
      app.family.invitations.add(
        const FamilyInvitation(id: '81', familyName: 'The Guptas'),
      );
      await app.launch(tester);
      await app.finishSplash(tester);

      app.messaging.emitOpened(
        const PushMessage(
          messageId: 'fcm-3',
          data: {'type': 'family_invitation', 'invitation_id': '../1'},
        ),
      );
      await tester.pumpAndSettle();

      expect(app.location, RoutePaths.familyInvitations);
      expect(find.text('The Guptas'), findsOneWidget);
      expect(find.text('From your notification'), findsNothing);
      expect(find.textContaining('no longer pending'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('sos_alert opens Home', (tester) async {
      final app = _App();
      await app.launch(tester);
      await app.finishSplash(tester);
      app.container.read(goRouterProvider).go(RoutePaths.map);
      await tester.pumpAndSettle();

      app.messaging.emitOpened(
        const PushMessage(messageId: 'fcm-2', data: {'type': 'sos_alert'}),
      );
      await tester.pumpAndSettle();

      expect(app.location, RoutePaths.home);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('sos (the backend\'s type) opens Home, like sos_alert', (
      tester,
    ) async {
      final app = _App();
      await app.launch(tester);
      await app.finishSplash(tester);
      app.container.read(goRouterProvider).go(RoutePaths.map);
      await tester.pumpAndSettle();

      app.messaging.emitOpened(
        const PushMessage(
          messageId: 'fcm-sos',
          data: {'type': 'sos', 'sos_id': '501', 'family_id': '12'},
        ),
      );
      await tester.pumpAndSettle();

      expect(app.location, RoutePaths.home);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('terminated (getInitialMessage)', () {
    testWidgets('family_invitation opens Pending Invitations once Splash has '
        'restored '
        'the session', (tester) async {
      final app = _App()..messaging.initialMessage = _invitation;
      await app.launch(tester);
      await tester.pump();
      expect(app.location, RoutePaths.authSplash);

      await app.finishSplash(tester);

      expect(app.location, RoutePaths.familyInvitations);
      await app.expectSafeCircleBelow(tester);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('SOS push tap with EYYE24_SOS_API on (fake SOS API)', () {
    const backendSos = PushMessage(
      messageId: 'fcm-sos-1',
      title: 'Emergency SOS',
      body: 'A family member needs assistance.',
      data: {
        'type': 'sos',
        'sos_id': '501',
        'family_id': '12',
        'notification_id': '9001',
      },
    );

    testWidgets('background: opens that alert over Home; Back returns to '
        'Home', (tester) async {
      final app = _App(sosApi: true);
      app.sos.details = sosTestAlert(familyId: '12', triggeredBy: '7');
      await app.launch(tester);
      await app.finishSplash(tester);
      app.container.read(goRouterProvider).go(RoutePaths.map);
      await tester.pumpAndSettle();

      app.messaging.emitOpened(backendSos);
      await tester.pumpAndSettle();

      expect(app.location, '/sos/alerts/12/501');
      expect(app.sos.detailCalls, ['501']);
      expect(find.text('SOS Alert'), findsOneWidget);
      expect(find.text('This SOS is active.'), findsOneWidget);

      app.container.read(goRouterProvider).pop();
      await tester.pumpAndSettle();
      expect(app.location, RoutePaths.home);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('terminated: opens that alert once Splash has restored the '
        'session', (tester) async {
      final app = _App(sosApi: true)..messaging.initialMessage = backendSos;
      app.sos.details = sosTestAlert(familyId: '12', triggeredBy: '7');
      await app.launch(tester);
      await tester.pump();
      expect(app.location, RoutePaths.authSplash);
      expect(app.sos.detailCalls, isEmpty);

      await app.finishSplash(tester);

      expect(app.location, '/sos/alerts/12/501');
      expect(app.sos.detailCalls, ['501']);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final (label, data) in const [
      ('missing sos_id', {'type': 'sos', 'family_id': '12'}),
      ('missing family_id', {'type': 'sos', 'sos_id': '501'}),
      ('malformed sos_id', {'type': 'sos', 'sos_id': 'abc', 'family_id': '12'}),
      (
        'malformed family_id',
        {'type': 'sos', 'sos_id': '501', 'family_id': '-3'},
      ),
      (
        'path in sos_id',
        {'type': 'sos', 'sos_id': '1/../2', 'family_id': '12'},
      ),
    ]) {
      testWidgets('$label: falls back to Home and loads no alert', (
        tester,
      ) async {
        final app = _App(sosApi: true);
        await app.launch(tester);
        await app.finishSplash(tester);
        app.container.read(goRouterProvider).go(RoutePaths.map);
        await tester.pumpAndSettle();

        app.messaging.emitOpened(
          PushMessage(messageId: 'fcm-$label', data: data),
        );
        await tester.pumpAndSettle();

        expect(app.location, RoutePaths.home);
        expect(app.sos.detailCalls, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('family_invitation still opens Pending Invitations', (
      tester,
    ) async {
      final app = _App(sosApi: true);
      await app.launch(tester);
      await app.finishSplash(tester);

      app.messaging.emitOpened(_invitation);
      await tester.pumpAndSettle();

      expect(app.location, RoutePaths.familyInvitations);
      await app.expectSafeCircleBelow(tester);
      expect(app.sos.detailCalls, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('SOS update push tap (sos_resolved, sos_acknowledged)', () {
    PushMessage update(String type, {String sosId = '501'}) => PushMessage(
      messageId: 'fcm-$type-$sosId',
      title: 'SOS update',
      body: 'Body',
      data: {
        'type': type,
        'sos_id': sosId,
        'family_id': '12',
        'notification_id': '9002',
      },
    );

    testWidgets('the SOS screen is already open as active: a tapped '
        'sos_resolved shows the resolved state, not the old one', (
      tester,
    ) async {
      final app = _App(sosApi: true);
      app.sos.details = sosTestAlert(familyId: '12', triggeredBy: '7');
      await app.launch(tester);
      await app.finishSplash(tester);
      app.container
          .read(goRouterProvider)
          .push(RoutePaths.sosAlertFor('12', '501'));
      await tester.pumpAndSettle();
      expect(find.text('This SOS is active.'), findsOneWidget);

      app.sos.details = sosTestAlert(
        familyId: '12',
        triggeredBy: '7',
        status: SosStatus.resolved,
      );
      app.messaging.emitOpened(update('sos_resolved'));
      await tester.pumpAndSettle();

      expect(app.location, '/sos/alerts/12/501');
      expect(find.text('This SOS has been resolved.'), findsOneWidget);
      expect(find.text('This SOS is active.'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('the sender taps sos_acknowledged while the alert is already '
        'open: the 15 s refresh keeps running, and stops once closed', (
      tester,
    ) async {
      final app = _App(sosApi: true);
      app.sos.details = sosTestAlert(familyId: '12');
      await app.launch(tester);
      await app.finishSplash(tester);
      app.container
          .read(goRouterProvider)
          .push(RoutePaths.sosAlertFor('12', '501'));
      await tester.pumpAndSettle();

      app.messaging.emitOpened(update('sos_acknowledged'));
      await tester.pumpAndSettle();
      expect(app.location, '/sos/alerts/12/501');
      final calls = app.sos.detailCalls.length;

      for (var i = 1; i <= 2; i++) {
        await tester.pump(const Duration(seconds: 15));
        await tester.pumpAndSettle();
        expect(app.sos.detailCalls, hasLength(calls + i));
      }

      app.container.read(goRouterProvider).pop();
      await tester.pumpAndSettle();
      final afterClose = app.sos.detailCalls.length;
      await tester.pump(const Duration(minutes: 2));
      expect(app.sos.detailCalls, hasLength(afterClose));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final type in ['sos_resolved', 'sos_acknowledged']) {
      testWidgets('$type, background: opens that alert over Home', (
        tester,
      ) async {
        final app = _App(sosApi: true);
        app.sos.details = sosTestAlert(familyId: '12');
        await app.launch(tester);
        await app.finishSplash(tester);
        app.container.read(goRouterProvider).go(RoutePaths.map);
        await tester.pumpAndSettle();

        app.messaging.emitOpened(update(type));
        await tester.pumpAndSettle();

        expect(app.location, '/sos/alerts/12/501');
        expect(app.sos.detailCalls, ['501']);
        app.container.read(goRouterProvider).pop();
        await tester.pumpAndSettle();
        expect(app.location, RoutePaths.home);
        await tester.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('$type, terminated: opens that alert once Splash has '
          'restored the session', (tester) async {
        final app = _App(sosApi: true)..messaging.initialMessage = update(type);
        app.sos.details = sosTestAlert(familyId: '12');
        await app.launch(tester);
        await tester.pump();
        expect(app.sos.detailCalls, isEmpty);

        await app.finishSplash(tester);

        expect(app.location, '/sos/alerts/12/501');
        expect(app.sos.detailCalls, ['501']);
        await tester.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('$type with a bad sos_id: Home, no alert loaded', (
        tester,
      ) async {
        final app = _App(sosApi: true);
        await app.launch(tester);
        await app.finishSplash(tester);
        app.container.read(goRouterProvider).go(RoutePaths.map);
        await tester.pumpAndSettle();

        app.messaging.emitOpened(update(type, sosId: 'abc'));
        await tester.pumpAndSettle();

        expect(app.location, RoutePaths.home);
        expect(app.sos.detailCalls, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });

  testWidgets('flag off (default): a valid SOS push opens Home and loads no '
      'alert', (tester) async {
    final app = _App();
    await app.launch(tester);
    await app.finishSplash(tester);
    app.container.read(goRouterProvider).go(RoutePaths.map);
    await tester.pumpAndSettle();

    app.messaging.emitOpened(
      const PushMessage(
        messageId: 'fcm-sos-off',
        data: {'type': 'sos', 'sos_id': '501', 'family_id': '12'},
      ),
    );
    await tester.pumpAndSettle();

    expect(app.location, RoutePaths.home);
    expect(app.sos.detailCalls, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
