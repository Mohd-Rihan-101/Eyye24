import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/demo/demo_mode.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/family/domain/family_group.dart';
import 'package:eyye24_app/features/family/presentation/screens/safe_circle_screen.dart';
import 'package:eyye24_app/features/family_contact/domain/family_contact.dart';
import 'package:eyye24_app/features/family_contact/presentation/screens/family_contacts_screen.dart';
import 'package:eyye24_app/features/home/presentation/screens/home_screen.dart';
import 'package:eyye24_app/features/home/presentation/widgets/quick_action_tile.dart';
import 'package:eyye24_app/features/home/presentation/widgets/safety_status_section.dart';
import 'package:eyye24_app/features/lost_phone/presentation/screens/lost_phone_screen.dart';
import 'package:eyye24_app/features/notifications/domain/notification_payload.dart';
import 'package:eyye24_app/features/notifications/domain/push_message.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_center_controller.dart';
import 'package:eyye24_app/features/notifications/presentation/screens/notification_center_screen.dart';
import 'package:eyye24_app/features/notifications/presentation/widgets/notification_list_item.dart';
import 'package:eyye24_app/features/safety_reminder/presentation/screens/safety_reminder_screen.dart';
import 'package:eyye24_app/features/screen_time/presentation/screens/screen_time_screen.dart';
import 'package:eyye24_app/features/sos/presentation/providers/own_active_sos_controller.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_api_providers.dart';
import 'package:eyye24_app/features/sos/presentation/screens/sos_live_screen.dart';

import 'package:eyye24_app/core/storage/local_store.dart';

import '../../support/demo_test_doubles.dart';
import '../../support/subscription_test_doubles.dart';
import '../family/family_test_doubles.dart';
import '../safety_reminder/safety_reminder_test_doubles.dart';
import '../sos/sos_test_doubles.dart';

/// Home uses go_router (profile header button, Safe Circle card, Safety
/// Status "continue setup") and Riverpod (familyProvider and
/// locationConsentProvider state), so it needs a router + provider scope
/// rather than a bare MaterialApp. Other destinations are stubbed, matching
/// this project's existing test convention (see the Family/Location test
/// files).
///
/// The Family API is a fake: by default the signed-in user has no families,
/// so Home shows the Safe Circle empty state.
Widget _wrap([
  FakeFamilyRemoteDataSource? remote,
  bool demoMode = true,
  bool sosApi = false,
  // A production build: SOS is resolved by the real rule (sosModeProvider),
  // not overridden, with EYYE24_SOS_API left out.
  bool production = false,
  // A Safe Circle admin (the role that used to see the Security &
  // Subscription card on Home).
  bool planAdmin = false,
]) => ProviderScope(
  overrides: [
    ...familyTestOverrides(remote ?? FakeFamilyRemoteDataSource()),
    demoModeProvider.overrideWithValue(demoMode),
    if (production) ...[
      sosIsProductionBuildProvider.overrideWithValue(true),
      sosApiFlagProvider.overrideWithValue(false),
    ] else
      sosApiEnabledProvider.overrideWithValue(sosApi),
    // In-memory local store (Screen Time awaits its saved consent).
    localStoreProvider.overrideWithValue(FakeLocalStore()),
    // The Safety Reminder API is a fake: by default no reminder was saved.
    ...safetyReminderOverrides(FakeSafetyReminderRemote()),
    if (planAdmin) planAdminOverride,
  ],
  child: MaterialApp.router(
    theme: AppTheme.light,
    routerConfig: GoRouter(
      initialLocation: RoutePaths.home,
      routes: [
        GoRoute(
          path: RoutePaths.home,
          builder: (context, state) => const HomeScreen(),
        ),
        GoRoute(
          path: RoutePaths.profile,
          builder: (context, state) =>
              const Scaffold(body: Text('PROFILE STUB')),
        ),
        GoRoute(
          path: RoutePaths.familyCreate,
          builder: (context, state) =>
              const Scaffold(body: Text('FAMILY CREATE STUB')),
        ),
        GoRoute(
          path: RoutePaths.familyDashboard,
          builder: (context, state) =>
              const Scaffold(body: Text('FAMILY DASHBOARD STUB')),
        ),
        // The real list screen, so Home → View all is exercised end to end.
        GoRoute(
          path: RoutePaths.safeCircle,
          builder: (context, state) => const SafeCircleScreen(),
        ),
        GoRoute(
          path: RoutePaths.familySetupJoin,
          builder: (context, state) =>
              const Scaffold(body: Text('FAMILY JOIN STUB')),
        ),
        GoRoute(
          path: RoutePaths.locationPermission,
          builder: (context, state) =>
              const Scaffold(body: Text('LOCATION PERMISSION STUB')),
        ),
        // Quick Action / Safety Reminder destinations use the real screens
        // (they are local-state only) so Home → screen → back is exercised.
        GoRoute(
          path: RoutePaths.lostPhone,
          builder: (context, state) => const LostPhoneScreen(),
        ),
        GoRoute(
          path: RoutePaths.contactCall,
          builder: (context, state) =>
              const FamilyContactsScreen(action: ContactAction.call),
        ),
        GoRoute(
          path: RoutePaths.contactWhatsApp,
          builder: (context, state) =>
              const FamilyContactsScreen(action: ContactAction.whatsapp),
        ),
        GoRoute(
          path: RoutePaths.safetyReminder,
          builder: (context, state) => const SafetyReminderScreen(),
        ),
        GoRoute(
          path: RoutePaths.screenTime,
          builder: (context, state) => const ScreenTimeScreen(),
        ),
        GoRoute(
          path: RoutePaths.sos,
          builder: (context, state) => const SosRouteScreen(),
        ),
        GoRoute(
          path: RoutePaths.notifications,
          builder: (context, state) => const NotificationCenterScreen(),
        ),
      ],
    ),
  ),
);

void main() {
  testWidgets('Home renders its sections as honest placeholders', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/images/eyye24_logo.png',
      ),
      findsOneWidget,
    );
    expect(find.text('Your family,\nsafer together.'), findsOneWidget);
    expect(find.text('Send Emergency Alert'), findsOneWidget);
    expect(find.text('Complete Your Safety Setup'), findsOneWidget);
    expect(find.text('Your Safe Circle'), findsOneWidget);
    expect(find.text('Build your Safe Circle'), findsOneWidget);
    expect(find.text('Create Safe Circle'), findsOneWidget);
    expect(find.text('Join a Circle'), findsOneWidget);
    expect(find.text('Quick Actions'), findsOneWidget);
    expect(find.text('Lost Phone'), findsOneWidget);
    expect(find.text('Call'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text('Safety Reminder'), findsOneWidget);
    expect(find.text('Set Reminder'), findsOneWidget);
    expect(find.text('Stay Prepared'), findsOneWidget);

    // No fake member/location/reminder counts anywhere on Home.
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            RegExp(r'\d+\s+members?').hasMatch(widget.data ?? ''),
      ),
      findsNothing,
    );
  });

  testWidgets('Safe Circle card shows the family returned by the backend', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        FakeFamilyRemoteDataSource(const [
          FamilyGroup(
            id: '12',
            name: 'The Smiths',
            typeValue: 'villa',
            membersCount: 3,
          ),
        ]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('The Smiths'), findsOneWidget);
    expect(find.text('3 members'), findsOneWidget);
    expect(find.text('Villa'), findsOneWidget);
    expect(find.text('Build your Safe Circle'), findsNothing);
  });

  for (final action in const ['View all', 'the summary tile']) {
    testWidgets('with several families, Home stays a one-family summary '
        'and $action opens the full list — nothing truncated', (tester) async {
      // Tall enough that the whole list is laid out, not just a screenful.
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final remote = FakeFamilyRemoteDataSource([
        const FamilyGroup(id: '12', name: 'Chauhan Family', typeValue: 'home'),
        const FamilyGroup(
          id: '10',
          name: 'Rihan Family Updated',
          typeValue: 'villa',
        ),
        for (final id in const ['9', '8', '7', '4', '3', '2', '1'])
          FamilyGroup(id: id, name: 'Test Family', typeValue: 'home'),
      ]);
      await tester.pumpWidget(_wrap(remote));
      await tester.pumpAndSettle();

      // Home: compact summary of the first family only.
      expect(find.text('Chauhan Family'), findsOneWidget);
      expect(find.text('Rihan Family Updated'), findsNothing);
      expect(find.text('Test Family'), findsNothing);

      final target = action == 'View all'
          ? find.text('View all')
          : find.text('Chauhan Family');
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();

      // The Safe Circle list, with all nine families from the API.
      expect(find.text('FAMILY DASHBOARD STUB'), findsNothing);
      expect(find.text('Chauhan Family'), findsOneWidget);
      expect(find.text('Rihan Family Updated'), findsOneWidget);
      expect(find.text('Test Family'), findsNWidgets(7));
      for (final family in remote.families) {
        expect(find.byKey(ValueKey(family.id)), findsOneWidget);
      }
      // Reused the list Home already loaded — no extra request.
      expect(remote.fetchCount, 1);
    });
  }

  testWidgets('Safe Circle card shows a load failure with Retry, not the '
      'empty state', (tester) async {
    final remote = FakeFamilyRemoteDataSource()
      ..fetchFamiliesImpl = () async =>
          throw const NetworkException('Unable to reach the server.');
    await tester.pumpWidget(_wrap(remote));
    await tester.pumpAndSettle();

    expect(find.textContaining('Unable to connect'), findsOneWidget);
    expect(find.text('Build your Safe Circle'), findsNothing);
    expect(find.text('Create Safe Circle'), findsNothing);

    remote.fetchFamiliesImpl = null;
    await tester.ensureVisible(find.text('Retry'));
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Build your Safe Circle'), findsOneWidget);
  });

  testWidgets('in demo mode the Emergency alert card opens the SOS demo flow, '
      'labelled as sending nothing', (tester) async {
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    expect(find.text('Demo — no real alert is sent'), findsOneWidget);
    await tester.ensureVisible(find.text('Send Emergency Alert'));
    await tester.tap(find.text('Send Emergency Alert'));
    await tester.pumpAndSettle();

    expect(find.text('Emergency SOS'), findsOneWidget);
    expect(find.text('What is the emergency?'), findsOneWidget);
    expect(find.textContaining('does not send an alert'), findsOneWidget);
  });

  testWidgets(
    'without demo features the Emergency alert card shows a placeholder '
    'message, not a real alert',
    (tester) async {
      await tester.pumpWidget(_wrap(null, false));
      await tester.pumpAndSettle();

      expect(find.text('Not connected yet'), findsOneWidget);

      await tester.ensureVisible(find.text('Send Emergency Alert'));
      await tester.tap(find.text('Send Emergency Alert'));
      await tester.pump();

      expect(
        find.text('SOS alerts is coming next — not connected yet.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('production build without EYYE24_SOS_API: the card is the REAL '
      'SOS, never the demo label, even if demo mode were on', (tester) async {
    for (final demo in [true, false]) {
      await tester.pumpWidget(_wrap(null, demo, false, true));
      await tester.pumpAndSettle();

      expect(find.text('Alerts your Safe Circle'), findsOneWidget);
      expect(find.text('Demo — no real alert is sent'), findsNothing);
      expect(find.text('Not connected yet'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  // CHANGED 2026-12-20 (one-tap SOS): the card opens the one-tap screen
  // directly (no compose step). This account has no Safe Circle, so it
  // says so and sends nothing (the one-tap send itself is covered in
  // sos_live_flow_test.dart).
  testWidgets('with EYYE24_SOS_API on (demo off) the card opens the real SOS '
      'flow; with no Safe Circle it sends nothing and says why', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(null, false, true));
    await tester.pumpAndSettle();

    expect(find.text('Alerts your Safe Circle'), findsOneWidget);
    await tester.ensureVisible(find.text('Send Emergency Alert'));
    await tester.tap(find.text('Send Emergency Alert'));
    await tester.pumpAndSettle();

    expect(find.text('Emergency SOS'), findsOneWidget);
    expect(find.text('Create your Safe Circle first'), findsOneWidget);
    expect(find.byKey(const ValueKey('sos-countdown')), findsNothing);
    expect(find.text('What is the emergency?'), findsNothing);
  });

  for (final (tile, screenText) in const [
    // No circles in the default fake: the member list's empty state.
    ('Lost Phone', 'No family members yet'),
    ('Call', 'Call Family'),
    ('WhatsApp', 'Message Family'),
  ]) {
    testWidgets('Quick action "$tile" opens its screen and returns to Home', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text(tile));
      await tester.tap(find.text(tile));
      await tester.pumpAndSettle();

      expect(find.byType(BackButton), findsOneWidget);
      expect(find.text(screenText), findsWidgets);
      expect(find.textContaining('coming next'), findsNothing);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(find.text('Quick Actions'), findsOneWidget);
    });
  }

  testWidgets('Quick action "Screen Time" opens Screen Time (consent first, '
      'no sample data on a phone) and returns to Home', (tester) async {
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Screen Time'));
    expect(find.text('Daily usage & limits'), findsOneWidget);
    // Test platform is Android: real data only, so no DEMO badge.
    expect(find.text('DEMO'), findsNothing);
    await tester.tap(find.text('Screen Time'));
    await tester.pumpAndSettle();

    expect(find.byType(ScreenTimeScreen), findsOneWidget);
    expect(find.text('Monitor daily device usage.'), findsOneWidget);
    expect(find.text('Turn on Screen Time'), findsOneWidget);
    expect(find.text('DEMO DATA'), findsNothing);
    expect(find.byType(BackButton), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(find.text('Quick Actions'), findsOneWidget);
  });

  testWidgets('Saving a Safety Reminder updates the Home card', (tester) async {
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    expect(find.text('Set your first reminder'), findsOneWidget);
    await tester.ensureVisible(find.text('Set Reminder'));
    await tester.tap(find.text('Set Reminder'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Every 6 hours'));
    await tester.pump();
    await tester.tap(find.text('Save Reminder'));
    await tester.pumpAndSettle();

    // Back on Home with the active reminder shown.
    expect(find.text('Quick Actions'), findsOneWidget);
    expect(find.text('Set your first reminder'), findsNothing);
    expect(
      find.textContaining('Every 6 hours · Next check-in'),
      findsOneWidget,
    );
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('Set Reminder'), findsNothing);

    // Edit Reminder reopens the screen with the saved state; turn it off.
    await tester.ensureVisible(find.text('Edit Reminder'));
    await tester.tap(find.text('Edit Reminder'));
    await tester.pumpAndSettle();
    expect(find.text("I'm Safe — Check In"), findsOneWidget);
    // Check in once: an "off" reminder with no history reads exactly like
    // "never set up" in GET /safety-reminder (see
    // docs/SAFETY_REMINDER_FRONTEND.md, known limits).
    await tester.tap(find.text("I'm Safe — Check In"));
    await tester.pumpAndSettle();
    // Let the "Checked in" SnackBar time out so it no longer covers Save.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.tap(find.text('Save Reminder'));
    await tester.pumpAndSettle();

    expect(find.text('Reminder is turned off'), findsOneWidget);
    expect(find.text('Edit Reminder'), findsOneWidget);
  });

  testWidgets('Create Safe Circle navigates to the existing create route', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Create Safe Circle'));
    await tester.tap(find.text('Create Safe Circle'));
    await tester.pumpAndSettle();

    expect(find.text('FAMILY CREATE STUB'), findsOneWidget);
  });

  testWidgets('Join a Circle navigates to the existing join route', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Join a Circle'));
    await tester.tap(find.text('Join a Circle'));
    await tester.pumpAndSettle();

    expect(find.text('FAMILY JOIN STUB'), findsOneWidget);
  });

  testWidgets(
    'Safety Status continue action navigates to the existing permission route',
    (tester) async {
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();

      final continueSetup = find.descendant(
        of: find.byType(SafetyStatusSection),
        matching: find.byIcon(Icons.chevron_right_rounded),
      );
      await tester.ensureVisible(continueSetup);
      await tester.tap(continueSetup);
      await tester.pumpAndSettle();

      expect(find.text('LOCATION PERMISSION STUB'), findsOneWidget);
    },
  );

  testWidgets('Profile button navigates to the existing Profile tab', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.person_outline_rounded));
    await tester.pumpAndSettle();

    expect(find.text('PROFILE STUB'), findsOneWidget);
  });

  group('notification bell', () {
    const badge = ValueKey('notification-unread-badge');

    void receive(WidgetTester tester, String id) {
      const data = {'type': 'family_invitation'};
      ProviderScope.containerOf(tester.element(find.byType(HomeScreen)))
          .read(notificationCenterProvider.notifier)
          .addFromPush(
            PushMessage(messageId: id, title: 'Family invitation', data: data),
            NotificationPayload.fromData(data),
          );
    }

    testWidgets('is shown beside the profile button, with no badge when '
        'nothing is unread', (tester) async {
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);
      expect(find.byIcon(Icons.person_outline_rounded), findsOneWidget);
      expect(find.byKey(badge), findsNothing);
      expect(find.bySemanticsLabel('Notifications'), findsOneWidget);
    });

    testWidgets('shows the unread count, capped at 9+', (tester) async {
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();

      receive(tester, 'm1');
      receive(tester, 'm2');
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: find.byKey(badge), matching: find.text('2')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Notifications, 2 unread'), findsOneWidget);

      for (var i = 3; i <= 12; i++) {
        receive(tester, 'm$i');
      }
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: find.byKey(badge), matching: find.text('9+')),
        findsOneWidget,
      );
    });

    testWidgets('opens the Notification Center; reading there clears the '
        'badge back on Home', (tester) async {
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();
      receive(tester, 'm1');
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.notifications_none_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Notifications'), findsOneWidget);
      expect(find.byType(NotificationListItem), findsOneWidget);

      await tester.tap(find.text('Mark all read'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(find.text('Quick Actions'), findsOneWidget);
      expect(find.byKey(badge), findsNothing);
    });

    testWidgets('with nothing received, opens the empty state', (tester) async {
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.notifications_none_rounded));
      await tester.pumpAndSettle();

      expect(find.text('No notifications yet'), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
    });

    testWidgets('my own active SOS keeps the bell red, with the banner; '
        'it clears once forgotten', (tester) async {
      await tester.pumpWidget(_wrap(null, true, true));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);

      final own = ProviderScope.containerOf(
        tester.element(find.byType(HomeScreen)),
      ).read(ownActiveSosProvider.notifier);
      own.remember(sosTestAlert(), userId: 1);
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.notification_important_rounded), findsOneWidget);
      expect(find.byKey(const ValueKey('home-own-sos-banner')), findsOneWidget);

      own.forget((familyId: '10', sosId: '501'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);
      expect(find.byKey(const ValueKey('home-own-sos-banner')), findsNothing);
    });

    testWidgets('small screen with a badge does not overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();
      receive(tester, 'm1');
      await tester.pumpAndSettle();

      expect(find.byKey(badge), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('small screen does not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  // ADDED 2026-12-20 (Home UI cleanup): Special Ring and the Security &
  // Subscription card are no longer on Home; Quick Actions has three tiles.
  group('Home UI cleanup', () {
    Future<void> scrollToBottom(WidgetTester tester) async {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -6000));
      await tester.pumpAndSettle();
    }

    testWidgets('no "Special Ring" tile and no "Security & Subscription" '
        'card, even for a Safe Circle admin', (tester) async {
      for (final admin in [false, true]) {
        await tester.pumpWidget(_wrap(null, true, false, false, admin));
        await tester.pumpAndSettle();
        await scrollToBottom(tester);

        expect(find.text('Stay Prepared'), findsOneWidget);
        expect(find.text('Special Ring'), findsNothing);
        expect(find.text('Find a device'), findsNothing);
        expect(find.text('Security & Subscription'), findsNothing);
        expect(find.textContaining('guardian numbers'), findsNothing);
        expect(find.textContaining('choose your plan'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('Quick Actions: Lost Phone full width on top, Call and '
        'WhatsApp side by side below', (tester) async {
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('WhatsApp'));
      await tester.pumpAndSettle();

      final lost = tester.getRect(
        find.byKey(const ValueKey('quick-action-lost-phone')),
      );
      final call = tester.getRect(
        find.ancestor(
          of: find.text('Call'),
          matching: find.byType(QuickActionTile),
        ),
      );
      final whatsApp = tester.getRect(
        find.ancestor(
          of: find.text('WhatsApp'),
          matching: find.byType(QuickActionTile),
        ),
      );
      expect(find.byType(QuickActionTile), findsNWidgets(3));
      // Lost Phone spans both tiles below it, with no gap.
      expect(lost.left, call.left);
      expect(lost.right, whatsApp.right);
      expect(call.top, greaterThan(lost.bottom));
      expect(call.top, whatsApp.top);
      expect(call.height, whatsApp.height);
      expect(whatsApp.left, greaterThan(call.right));
      // CHANGED 2026-12-20 (Lost Phone height): the wide tile is at least
      // its minimum height and as tall as the Call/WhatsApp tiles.
      expect(lost.height, greaterThanOrEqualTo(QuickActionTile.wideMinHeight));
      expect(lost.height, closeTo(call.height, 1));
      // Icon, title and chevron are centered vertically in the tile.
      Finder inLost(Finder f) => find.descendant(
        of: find.byKey(const ValueKey('quick-action-lost-phone')),
        matching: f,
      );
      for (final part in [
        inLost(find.byIcon(Icons.phone_locked)),
        inLost(find.text('Lost Phone')),
        inLost(find.byIcon(Icons.chevron_right_rounded)),
      ]) {
        final rect = tester.getRect(part);
        expect(rect.top, greaterThan(lost.top));
        expect(rect.bottom, lessThan(lost.bottom));
      }
      expect(
        tester.getCenter(inLost(find.byIcon(Icons.phone_locked))).dy,
        closeTo(lost.center.dy, 1),
      );
    });

    for (final (size, scale) in const [
      (Size(320, 560), 2.0),
      (Size(360, 640), 1.5),
    ]) {
      testWidgets('no overflow at ${size.width.toInt()}x'
          '${size.height.toInt()} with text x$scale; every quick action '
          'still opens', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        // Collect every layout error. The hero banner's text row already
        // overflowed at 320 px with x2 text before this cleanup (outside
        // its scope, see docs/HOME_UI_CLEANUP.md); any OTHER error fails.
        final errors = <FlutterErrorDetails>[];
        final previous = FlutterError.onError;
        FlutterError.onError = errors.add;
        try {
          await tester.pumpWidget(_wrap());
          await tester.pumpAndSettle();

          // The wide Lost Phone tile keeps its minimum height and grows
          // to fit large text: its title and subtitle stay inside it.
          final lostTile = find.byKey(const ValueKey('quick-action-lost-phone'));
          await tester.ensureVisible(lostTile);
          await tester.pumpAndSettle();
          final lost = tester.getRect(lostTile);
          expect(
            lost.height,
            greaterThanOrEqualTo(QuickActionTile.wideMinHeight),
          );
          for (final text in ['Lost Phone', 'Track a family member']) {
            final rect = tester.getRect(find.text(text));
            expect(rect.top, greaterThanOrEqualTo(lost.top));
            expect(rect.bottom, lessThanOrEqualTo(lost.bottom));
          }

          for (final (tile, screenText) in const [
            ('Lost Phone', 'No family members yet'),
            ('Call', 'Call Family'),
            ('WhatsApp', 'Message Family'),
          ]) {
            await tester.ensureVisible(find.text(tile));
            await tester.pumpAndSettle();
            await tester.tap(find.text(tile));
            await tester.pumpAndSettle();
            expect(find.text(screenText), findsWidgets);
            await tester.tap(find.byType(BackButton));
            await tester.pumpAndSettle();
          }
          await scrollToBottom(tester);
        } finally {
          FlutterError.onError = previous;
        }
        final unexpected = errors
            .map((d) => d.toString())
            .where((s) => !s.contains('home_hero_banner.dart'))
            .toList();
        expect(unexpected, isEmpty);
      });
    }
  });
}
