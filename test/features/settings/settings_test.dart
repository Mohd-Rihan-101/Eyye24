import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:eyye24_app/core/demo/demo_mode.dart';
import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/router/route_paths.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/auth/domain/auth_user.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:eyye24_app/features/auth/presentation/providers/logout_hooks.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/family/domain/family_member.dart';
import 'package:eyye24_app/features/family/presentation/providers/demo_family_controller.dart';
import 'package:eyye24_app/features/location/presentation/providers/location_consent_controller.dart';
import 'package:eyye24_app/features/location/presentation/providers/tracking_mode_controller.dart';
import 'package:eyye24_app/features/profile/presentation/providers/profile_providers.dart';
import 'package:eyye24_app/features/profile/presentation/screens/delete_account_screen.dart';
import 'package:eyye24_app/features/profile/presentation/screens/edit_profile_screen.dart';
import 'package:eyye24_app/features/profile/presentation/screens/profile_screen.dart';
import 'package:eyye24_app/features/profile/presentation/providers/account_deletion_controller.dart';
import 'package:eyye24_app/features/profile/presentation/screens/delete_account_otp_screen.dart';
import 'package:eyye24_app/features/settings/domain/legal_document.dart';
import 'package:eyye24_app/features/settings/presentation/providers/app_preferences_controller.dart';
import 'package:eyye24_app/features/settings/presentation/providers/feedback_controller.dart';
import 'package:eyye24_app/features/settings/presentation/screens/about_screen.dart';
import 'package:eyye24_app/features/settings/presentation/screens/feedback_screen.dart';
import 'package:eyye24_app/features/settings/presentation/screens/help_support_screen.dart';
import 'package:eyye24_app/features/settings/presentation/screens/location_settings_screen.dart';
import 'package:eyye24_app/features/settings/presentation/screens/notification_settings_screen.dart';
import 'package:eyye24_app/features/settings/presentation/screens/permissions_screen.dart';
import 'package:eyye24_app/features/settings/presentation/screens/privacy_security_screen.dart';
import 'package:eyye24_app/features/settings/presentation/screens/settings_screen.dart';
import 'package:eyye24_app/features/sos/presentation/providers/sos_demo_controller.dart';

import '../../support/demo_test_doubles.dart';
import '../auth/test_doubles.dart';
import '../family/family_test_doubles.dart';
import '../location/location_test_doubles.dart';
import '../profile/account_deletion_test_doubles.dart';

late FakeLocalStore store;
late FakeAuthRemoteDataSource authRemote;
late FakeAuthLocalStorage authLocal;
late FakeProfileRemoteDataSource profileRemote;
late FakeAccountDeletionRemoteDataSource accountDeletion;
late GoRouter router;

Widget _stub(String label) => Scaffold(
  appBar: AppBar(),
  body: Center(child: Text(label)),
);

/// The real Profile + Settings screens on a router shaped like the app's;
/// destinations owned by other features are stubs.
Widget _app({String initial = RoutePaths.settings, bool demoMode = true}) {
  GoRoute route(String path, Widget Function() build) =>
      GoRoute(path: path, builder: (context, state) => build());

  router = GoRouter(
    initialLocation: initial,
    routes: [
      route(RoutePaths.profile, () => const ProfileScreen()),
      route(RoutePaths.profileEdit, () => const EditProfileScreen()),
      route(
        RoutePaths.profileDeleteAccount,
        () => const DeleteAccountScreen(),
      ),
      route(
        RoutePaths.profileDeleteAccountVerify,
        () => const DeleteAccountOtpScreen(),
      ),
      route(RoutePaths.settings, () => const SettingsScreen()),
      route(
        RoutePaths.settingsNotifications,
        () => const NotificationSettingsScreen(),
      ),
      route(RoutePaths.settingsLocation, () => const LocationSettingsScreen()),
      route(RoutePaths.settingsPrivacy, () => const PrivacySecurityScreen()),
      route(RoutePaths.settingsPermissions, () => const PermissionsScreen()),
      route(RoutePaths.settingsHelp, () => const HelpSupportScreen()),
      route(RoutePaths.settingsFeedback, () => const FeedbackScreen()),
      route(RoutePaths.settingsAbout, () => const AboutScreen()),
      GoRoute(
        path: RoutePaths.settingsLegal,
        builder: (context, state) => LegalDocumentScreen(
          document: LegalDocument.fromName(state.pathParameters['document']),
        ),
      ),
      route(RoutePaths.authMobileNumber, () => _stub('LOGIN STUB')),
      route(RoutePaths.safeCircle, () => _stub('SAFE CIRCLE STUB')),
      route(RoutePaths.map, () => _stub('MAP STUB')),
      route(RoutePaths.notifications, () => _stub('NOTIFICATIONS STUB')),
      route(RoutePaths.safetyReminder, () => _stub('REMINDER STUB')),
      route(RoutePaths.locationPermission, () => _stub('LOCATION SETUP STUB')),
      route(
        RoutePaths.securityUninstallProtection,
        () => _stub('GUARDIANS STUB'),
      ),
      route(RoutePaths.securityPlans, () => _stub('PLANS STUB')),
    ],
  );
  return ProviderScope(
    overrides: [
      familyRemoteOverride,
      authRemoteDataSourceProvider.overrideWithValue(authRemote),
      authLocalStorageProvider.overrideWithValue(authLocal),
      authSessionProvider.overrideWith(AuthenticatedSession.new),
      profileRemoteDataSourceProvider.overrideWithValue(profileRemote),
      accountDeletionRemoteDataSourceProvider.overrideWithValue(
        accountDeletion,
      ),
      localStoreProvider.overrideWithValue(store),
      demoModeProvider.overrideWithValue(demoMode),
      // These tests cover the local (pre-Phase-1) Location sharing screen;
      // the live one is in test/features/location/.
      locationApiOff,
    ],
    child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
  );
}

final familyRemoteOverride = familyTestOverrides(
  FakeFamilyRemoteDataSource(),
).first;

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _start(WidgetTester tester, Widget app) async {
  tester.view.physicalSize = const Size(800, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    store = FakeLocalStore();
    authRemote = FakeAuthRemoteDataSource();
    authLocal = FakeAuthLocalStorage()..token = 'stored-token';
    profileRemote = FakeProfileRemoteDataSource();
    accountDeletion = FakeAccountDeletionRemoteDataSource();
  });

  group('Profile tab', () {
    testWidgets('shows the saved profile with a masked number and opens '
        'Settings', (tester) async {
      await _start(tester, _app(initial: RoutePaths.profile));

      expect(find.text('Asha Verma'), findsOneWidget);
      expect(find.text('+91 •••••• 3210'), findsOneWidget);
      expect(find.textContaining('9876543210'), findsNothing);

      await _tap(tester, find.text('Settings'));
      expect(find.text('Preferences'.toUpperCase()), findsOneWidget);
    });

    for (final (row, destination) in const [
      ('Edit profile', 'Save Changes'),
      // Choose Plan shows the current plan (no forced purchase flow).
      ('Subscription', 'PLANS STUB'),
      ('Notifications', 'NOTIFICATIONS STUB'),
      ('Help & support', 'Frequently asked questions'),
    ]) {
      testWidgets('"$row" opens its screen', (tester) async {
        await _start(tester, _app(initial: RoutePaths.profile));

        await _tap(tester, find.text(row));

        expect(find.text(destination), findsOneWidget);
      });
    }
  });

  group('Settings home', () {
    for (final (row, destination) in const [
      ('Edit profile', 'Save Changes'),
      ('Notifications', 'Notify me about'),
      ('Location sharing', 'Tracking mode'),
      ('Safe Circle', 'SAFE CIRCLE STUB'),
      ('Safety reminder', 'REMINDER STUB'),
      ('Privacy & security', 'Guardian contacts'),
      ('App permissions', 'Battery optimisation'),
      ('Help & support', 'Frequently asked questions'),
      ('Send feedback', 'Save Feedback'),
      ('About EYYE24', 'Version'),
      ('Terms of Service', 'Using EYYE24'),
      ('Privacy Policy', 'What we collect'),
    ]) {
      testWidgets('"$row" opens its screen', (tester) async {
        await _start(tester, _app());

        await _tap(tester, find.text(row));

        expect(
          find.textContaining(RegExp(destination, caseSensitive: false)),
          findsWidgets,
        );
      });
    }

    testWidgets('the demo section is absent when demo features are off', (
      tester,
    ) async {
      await _start(tester, _app(demoMode: false));

      expect(find.text('Reset demo data'), findsNothing);
      expect(find.text('Log Out'), findsOneWidget);
    });

    testWidgets('small screen with large text does not overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 560);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final initial in [
        RoutePaths.profile,
        RoutePaths.settings,
        RoutePaths.settingsNotifications,
        RoutePaths.settingsLocation,
        RoutePaths.settingsPrivacy,
        RoutePaths.settingsPermissions,
        RoutePaths.settingsHelp,
        RoutePaths.settingsFeedback,
        RoutePaths.settingsAbout,
        RoutePaths.profileEdit,
        RoutePaths.profileDeleteAccount,
      ]) {
        await tester.pumpWidget(_app(initial: initial));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: initial);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });
  });

  group('Notification preferences', () {
    testWidgets('a switch updates state, is saved for the user, and says it '
        'is local', (tester) async {
      await _start(tester, _app(initial: RoutePaths.settingsNotifications));

      expect(find.textContaining('saved on this device'), findsOneWidget);
      expect(find.text('Not requested yet'), findsOneWidget);
      final invitations = find.widgetWithText(
        MergeSemantics,
        'Family invitations',
      );
      expect(
        tester.widget<Switch>(
          find.descendant(of: invitations, matching: find.byType(Switch)),
        ).value,
        isTrue,
      );

      await _tap(tester, find.text('Family invitations'));

      final preferences = _container(tester).read(appPreferencesProvider);
      expect(
        preferences.isEnabled(NotificationPreference.familyInvitations),
        isFalse,
      );
      expect(preferences.isEnabled(NotificationPreference.sosAlerts), isTrue);
      expect(
        tester.widget<Switch>(
          find.descendant(of: invitations, matching: find.byType(Switch)),
        ).value,
        isFalse,
      );
      expect(
        store.values['eyye24_local_preferences_1'],
        contains('family_invitations'),
      );
    });

    testWidgets('switching SOS alerts off warns the user', (tester) async {
      await _start(tester, _app(initial: RoutePaths.settingsNotifications));
      expect(find.textContaining('may miss an emergency'), findsNothing);

      await _tap(tester, find.text('SOS alerts'));

      expect(find.textContaining('may miss an emergency'), findsOneWidget);
    });

    testWidgets('saved preferences are restored', (tester) async {
      store.values['eyye24_local_preferences_1'] =
          '{"disabled_notifications":["general"]}';
      await _start(tester, _app(initial: RoutePaths.settingsNotifications));

      final general = find.widgetWithText(MergeSemantics, 'General updates');
      expect(
        tester.widget<Switch>(
          find.descendant(of: general, matching: find.byType(Switch)),
        ).value,
        isFalse,
      );
    });
  });

  testWidgets('Location sharing: the switch and tracking mode update the '
      'app\'s location state, without claiming to change a permission', (
    tester,
  ) async {
    await _start(tester, _app(initial: RoutePaths.settingsLocation));
    final container = _container(tester);
    expect(find.text('Sharing is off'), findsOneWidget);

    await _tap(tester, find.text('Share my location with my Safe Circle'));
    expect(
      container.read(locationConsentProvider),
      LocationConsentState.consented,
    );
    expect(find.text('Sharing is on'), findsOneWidget);

    await _tap(tester, find.text('Emergency only'));
    expect(container.read(trackingModeProvider), TrackingMode.emergencyOnly);
    expect(find.textContaining('only during an SOS alert'), findsOneWidget);
    expect(
      find.textContaining('do not grant or revoke the system location'),
      findsOneWidget,
    );

    await _tap(tester, find.text('Run location setup again'));
    expect(find.text('LOCATION SETUP STUB'), findsOneWidget);
  });

  testWidgets('Privacy & security: unavailable actions explain themselves '
      'instead of pretending to work', (tester) async {
    await _start(tester, _app(initial: RoutePaths.settingsPrivacy));

    await _tap(tester, find.text('Deactivate account'));
    expect(find.textContaining('nothing has been deactivated'), findsOneWidget);
    await _tap(tester, find.text('OK'));

    await _tap(tester, find.text('Change mobile number'));
    expect(find.textContaining('has not been changed'), findsOneWidget);
    await _tap(tester, find.text('OK'));

    await _tap(tester, find.text('Guardian contacts'));
    expect(find.text('GUARDIANS STUB'), findsOneWidget);
  });

  testWidgets('Permissions shows the real notification status and never '
      'invents one for the rest', (tester) async {
    await _start(tester, _app(initial: RoutePaths.settingsPermissions));

    expect(find.text('Not asked'), findsOneWidget);
    expect(find.text('Not requested'), findsNWidgets(4));
    expect(find.text('Allowed'), findsNothing);
  });

  testWidgets('Help: FAQs expand, and support contact is honestly '
      'unavailable', (tester) async {
    await _start(tester, _app(initial: RoutePaths.settingsHelp));

    expect(find.textContaining('your family group'), findsNothing);
    await _tap(tester, find.text('What is a Safe Circle?'));
    expect(find.textContaining('your family group'), findsOneWidget);

    await _tap(tester, find.text('Contact support'));
    expect(find.textContaining('have not been published yet'), findsOneWidget);
  });

  group('Feedback form', () {
    testWidgets('validates the rating and message', (tester) async {
      await _start(tester, _app(initial: RoutePaths.settingsFeedback));

      await _tap(tester, find.text('Save Feedback'));
      expect(find.text('Choose a rating'), findsOneWidget);
      expect(find.text('Enter your feedback'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), 'Too short');
      await tester.pumpAndSettle();
      expect(find.textContaining('at least 10 characters'), findsOneWidget);
      expect(_container(tester).read(feedbackProvider), isEmpty);
    });

    testWidgets('a valid entry is saved locally and never reported as sent', (
      tester,
    ) async {
      await _start(tester, _app());
      await _tap(tester, find.text('Send feedback'));

      await tester.tap(find.byTooltip('4 stars'));
      await tester.enterText(
        find.byType(TextFormField),
        'The Safe Circle list is easy to use.',
      );
      await _tap(tester, find.text('Save Feedback'));

      // Back on Settings with an honest confirmation.
      expect(
        find.text('Saved on this device. Feedback is not sent to EYYE24 yet.'),
        findsOneWidget,
      );
      expect(find.text('Save Feedback'), findsNothing);
      final entry = _container(tester).read(feedbackProvider).single;
      expect(entry.rating, 4);
      expect(entry.message, 'The Safe Circle list is easy to use.');
    });
  });

  group('Edit profile (real Profile API)', () {
    testWidgets('an invalid name is rejected without a request', (
      tester,
    ) async {
      await _start(tester, _app(initial: RoutePaths.profile));
      await _tap(tester, find.text('Edit profile'));

      await tester.enterText(find.byType(TextFormField).first, 'A');
      await _tap(tester, find.text('Save Changes'));

      expect(find.textContaining('at least 2 characters'), findsOneWidget);
      expect(profileRemote.updateProfileCalls, isEmpty);
    });

    testWidgets('a valid save goes through the Profile API and reports '
        'success only once the backend confirms it', (tester) async {
      authRemote.fetchMeImpl = () async => const MeResult(
        user: AuthUser(
          id: 1,
          mobile: '+919876543210',
          name: 'Asha V',
          ageGroup: 'adult',
          relationship: 'mother',
        ),
        isProfileComplete: true,
      );
      await _start(tester, _app(initial: RoutePaths.profile));
      // The test session's user has no age group / relationship yet.
      _container(tester)
          .read(authSessionProvider.notifier)
          .setAuthenticated(user: testAuthUserProfiled, isProfileComplete: true);
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Edit profile'));

      await tester.enterText(find.byType(TextFormField).first, 'Asha V');
      await _tap(tester, find.text('Save Changes'));

      final request = profileRemote.updateProfileCalls.single;
      expect(request.name, 'Asha V');
      expect(request.ageGroup.apiValue, 'adult');
      expect(find.text('Profile updated.'), findsOneWidget);
      // Back on the Profile tab, showing what `/me` returned.
      expect(find.text('Save Changes'), findsNothing);
      expect(find.text('Asha V'), findsOneWidget);
    });

    testWidgets('a failed save shows the error and stays on the form', (
      tester,
    ) async {
      profileRemote.updateProfileImpl = (_) async =>
          throw const NetworkException('offline');
      await _start(tester, _app(initial: RoutePaths.profile));
      _container(tester)
          .read(authSessionProvider.notifier)
          .setAuthenticated(user: testAuthUserProfiled, isProfileComplete: true);
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Edit profile'));

      await _tap(tester, find.text('Save Changes'));

      expect(find.text('Save Changes'), findsOneWidget);
      expect(find.text('Profile updated.'), findsNothing);
      expect(find.textContaining('connect'), findsWidgets);
    });
  });

  group('Logout', () {
    for (final initial in [RoutePaths.profile, RoutePaths.settings]) {
      testWidgets('from $initial asks first; Cancel keeps the session', (
        tester,
      ) async {
        await _start(tester, _app(initial: initial));

        await _tap(tester, find.text('Log Out'));
        expect(find.text('Log out?'), findsOneWidget);
        await _tap(tester, find.text('Cancel'));

        expect(find.text('Log out?'), findsNothing);
        expect(authRemote.logoutCallCount, 0);
        expect(authLocal.token, 'stored-token');
        expect(find.text('LOGIN STUB'), findsNothing);
      });

      testWidgets('from $initial, confirming runs the real logout and opens '
          'Login', (tester) async {
        await _start(tester, _app(initial: initial));

        await _tap(tester, find.text('Log Out'));
        await _tap(
          tester,
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Log Out'),
          ),
        );

        expect(authRemote.logoutCallCount, 1);
        expect(authLocal.token, isNull);
        expect(
          _container(tester).read(authSessionProvider).status,
          AuthSessionStatus.unauthenticated,
        );
        expect(find.text('LOGIN STUB'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
      });
    }

    testWidgets('a failed logout request still signs the user out locally', (
      tester,
    ) async {
      authRemote.logoutImpl = () async =>
          throw const NetworkException('offline');
      await _start(tester, _app());

      await _tap(tester, find.text('Log Out'));
      await _tap(
        tester,
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Log Out'),
        ),
      );

      expect(authLocal.token, isNull);
      expect(find.text('LOGIN STUB'), findsOneWidget);
    });
  });

  group('Delete Account', () {
    const confirmTitle = 'Are you sure you want to delete your account?';

    Finder continueButton() => find.widgetWithText(ElevatedButton, 'Continue');

    Future<void> openDeleteAccount(WidgetTester tester, String initial) async {
      await _start(tester, _app(initial: initial));
      await _tap(tester, find.text('Delete Account'));
    }

    void expectSessionUntouched(WidgetTester tester) {
      expect(authRemote.logoutCallCount, 0);
      expect(authLocal.token, 'stored-token');
      expect(
        _container(tester).read(authSessionProvider).status,
        AuthSessionStatus.authenticated,
      );
      expect(find.text('LOGIN STUB'), findsNothing);
    }

    for (final initial in [RoutePaths.profile, RoutePaths.settings]) {
      testWidgets('from $initial, the row opens the information screen', (
        tester,
      ) async {
        await _start(tester, _app(initial: initial));
        expect(
          find.text('Permanently delete your account and associated data.'),
          findsOneWidget,
        );
        expect(find.text('Log Out'), findsOneWidget);

        await _tap(tester, find.text('Delete Account'));

        expect(find.byType(DeleteAccountScreen), findsOneWidget);
        expect(find.textContaining('subject to applicable'), findsOneWidget);
        for (final (_, label) in DeleteAccountScreen.affectedData) {
          expect(find.text(label), findsOneWidget);
        }
        expect(
          find.text(
            'This action may be permanent and cannot be undone once '
            'deletion is completed.',
          ),
          findsOneWidget,
        );
        expect(continueButton(), findsOneWidget);
      });

      testWidgets('from $initial, Cancel returns to the previous screen', (
        tester,
      ) async {
        await openDeleteAccount(tester, initial);

        await _tap(tester, find.widgetWithText(OutlinedButton, 'Cancel'));

        expect(find.byType(DeleteAccountScreen), findsNothing);
        expect(find.text('Log Out'), findsOneWidget);
        expectSessionUntouched(tester);
      });
    }

    Finder sendOtpButton() => find.widgetWithText(ElevatedButton, 'Send OTP');
    Finder confirmDeleteButton() =>
        find.widgetWithText(ElevatedButton, 'Confirm Delete Account');

    /// Profile -> Delete Account -> Continue -> Send OTP -> OTP screen.
    Future<void> openOtpScreen(WidgetTester tester) async {
      await openDeleteAccount(tester, RoutePaths.profile);
      await _tap(tester, continueButton());
      await _tap(tester, sendOtpButton());
      expect(find.byType(DeleteAccountOtpScreen), findsOneWidget);
    }

    Future<void> enterOtp(WidgetTester tester, String code) async {
      await tester.enterText(find.byType(TextField).first, code);
      await tester.pumpAndSettle();
    }

    testWidgets('Continue asks for confirmation; Cancel closes it without '
        'requesting an OTP', (tester) async {
      await openDeleteAccount(tester, RoutePaths.profile);

      await _tap(tester, continueButton());
      expect(find.text(confirmTitle), findsOneWidget);
      expect(
        find.textContaining('send a verification OTP to your registered'),
        findsOneWidget,
      );

      await _tap(tester, find.widgetWithText(TextButton, 'Cancel'));

      expect(find.text(confirmTitle), findsNothing);
      expect(find.byType(DeleteAccountScreen), findsOneWidget);
      expect(accountDeletion.sendOtpCallCount, 0);
      expectSessionUntouched(tester);
    });

    testWidgets('Send OTP calls the API once, opens the OTP screen and does '
        'not delete anything yet', (tester) async {
      await openOtpScreen(tester);

      expect(accountDeletion.sendOtpCallCount, 1);
      expect(accountDeletion.deleteAccountCalls, isEmpty);
      expect(find.text('Verify Your Identity'), findsOneWidget);
      expect(find.textContaining('has been requested'), findsOneWidget);
      // Only the masked number is shown.
      expect(find.text('+91 •••••• 3210'), findsOneWidget);
      expect(find.textContaining('9876543210'), findsNothing);
      expectSessionUntouched(tester);
    });

    testWidgets('while the OTP request runs, Send OTP shows a loader and '
        'cannot be tapped again', (tester) async {
      final pending = Completer<void>();
      accountDeletion.sendOtpImpl = () => pending.future;
      await openDeleteAccount(tester, RoutePaths.profile);
      await _tap(tester, continueButton());

      await tester.tap(sendOtpButton());
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(CircularProgressIndicator));
      await tester.pump();
      expect(accountDeletion.sendOtpCallCount, 1);

      pending.complete();
      await tester.pumpAndSettle();
      expect(find.byType(DeleteAccountOtpScreen), findsOneWidget);
    });

    testWidgets('a failed OTP request is explained in the sheet and goes no '
        'further', (tester) async {
      accountDeletion.sendOtpImpl = () async =>
          throw const NetworkException('offline');
      await openDeleteAccount(tester, RoutePaths.profile);
      await _tap(tester, continueButton());

      await _tap(tester, sendOtpButton());

      expect(find.text(confirmTitle), findsOneWidget);
      expect(find.textContaining('Unable to connect'), findsOneWidget);
      expect(find.byType(DeleteAccountOtpScreen), findsNothing);
      expectSessionUntouched(tester);
    });

    testWidgets('a correct OTP deletes the account, then signs out locally '
        'and opens Login', (tester) async {
      await openOtpScreen(tester);
      var hookRuns = 0;
      _container(tester).read(logoutHooksProvider).add(() async => hookRuns++);

      await enterOtp(tester, '482915');
      await _tap(tester, confirmDeleteButton());

      expect(accountDeletion.deleteAccountCalls, ['482915']);
      expect(hookRuns, 1);
      // The account is gone server-side: no logout request is sent.
      expect(authRemote.logoutCallCount, 0);
      expect(authLocal.token, isNull);
      expect(
        _container(tester).read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
      expect(find.text('LOGIN STUB'), findsOneWidget);
      expect(find.text('Your EYYE24 account has been deleted.'), findsOneWidget);
    });

    for (final (name, error, message) in [
      (
        'an incorrect OTP',
        const ValidationException('The OTP is invalid.'),
        'The OTP is invalid.',
      ),
      (
        'an expired OTP',
        const ValidationException('The OTP has expired.'),
        'The OTP has expired.',
      ),
      (
        'a network failure',
        const NetworkException('offline'),
        'Unable to connect',
      ),
      (
        'a server error',
        const ServerException('Server Error', statusCode: 500),
        'Our server is having trouble',
      ),
      (
        'a 200 with success:false',
        const ServerException('Account could not be deleted.'),
        'Account could not be deleted.',
      ),
    ]) {
      testWidgets('$name keeps the user signed in and shows why', (
        tester,
      ) async {
        accountDeletion.deleteAccountImpl = (_) async => throw error;
        await openOtpScreen(tester);

        await enterOtp(tester, '111111');
        await _tap(tester, confirmDeleteButton());

        expect(accountDeletion.deleteAccountCalls, ['111111']);
        expect(find.textContaining(message), findsOneWidget);
        expect(find.byType(DeleteAccountOtpScreen), findsOneWidget);
        expect(find.textContaining('has been deleted'), findsNothing);
        expectSessionUntouched(tester);
      });
    }

    testWidgets('a missing or short OTP is rejected without a request', (
      tester,
    ) async {
      await openOtpScreen(tester);

      await _tap(tester, confirmDeleteButton());
      expect(find.text('Enter the verification code.'), findsOneWidget);

      await enterOtp(tester, '123');
      await _tap(tester, confirmDeleteButton());
      expect(find.text('Enter the 6-digit verification code.'), findsOneWidget);

      expect(accountDeletion.deleteAccountCalls, isEmpty);
      expectSessionUntouched(tester);
    });

    testWidgets('a 401 on DELETE with a still-valid session is shown as an '
        'error, not a sign-out', (tester) async {
      accountDeletion.deleteAccountImpl = (_) async =>
          throw const UnauthorizedException('Invalid OTP.', statusCode: 401);
      authRemote.fetchMeImpl = () async =>
          const MeResult(user: testAuthUserComplete, isProfileComplete: true);
      await openOtpScreen(tester);

      await enterOtp(tester, '222222');
      await _tap(tester, confirmDeleteButton());

      expect(find.text('Invalid OTP.'), findsOneWidget);
      expectSessionUntouched(tester);
    });

    testWidgets('a 401 on DELETE with an expired session signs out without '
        'claiming a deletion', (tester) async {
      accountDeletion.deleteAccountImpl = (_) async =>
          throw const UnauthorizedException('Unauthenticated.', statusCode: 401);
      authRemote.fetchMeImpl = () async =>
          throw const UnauthorizedException('Unauthenticated.', statusCode: 401);
      await openOtpScreen(tester);

      await enterOtp(tester, '333333');
      await _tap(tester, confirmDeleteButton());

      expect(
        _container(tester).read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
      expect(find.textContaining('has been deleted'), findsNothing);
    });

    testWidgets('Resend OTP calls the send API again', (tester) async {
      await openOtpScreen(tester);

      await _tap(tester, find.widgetWithText(TextButton, 'Resend OTP'));

      expect(accountDeletion.sendOtpCallCount, 2);
      expect(find.textContaining('new verification code'), findsOneWidget);
      expect(accountDeletion.deleteAccountCalls, isEmpty);
    });

    testWidgets('a rate-limited resend waits for retry_after', (tester) async {
      await openOtpScreen(tester);
      accountDeletion.sendOtpImpl = () async => throw const ServerException(
        'Too many requests.',
        statusCode: 429,
        retryAfterSeconds: 30,
      );

      await _tap(tester, find.widgetWithText(TextButton, 'Resend OTP'));

      expect(find.textContaining('Too many requests.'), findsOneWidget);
      expect(find.text('Resend OTP in 30s'), findsOneWidget);
      await tester.pump(const Duration(seconds: 31));
      expect(find.text('Resend OTP'), findsOneWidget);
    });

    testWidgets('the sheet and the OTP screen fit a small screen with large '
        'text', (tester) async {
      tester.view.physicalSize = const Size(320, 560);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_app(initial: RoutePaths.profileDeleteAccount));
      await tester.pumpAndSettle();

      await _tap(tester, continueButton());
      expect(tester.takeException(), isNull);
      expect(sendOtpButton(), findsOneWidget);

      await _tap(tester, sendOtpButton());
      expect(tester.takeException(), isNull);
      expect(find.byType(DeleteAccountOtpScreen), findsOneWidget);
    });
  });

  group('Reset demo data', () {
    testWidgets('clears demo data after confirmation and leaves preferences '
        'alone', (tester) async {
      await _start(tester, _app());
      final container = _container(tester);
      container
          .read(demoFamilyProvider.notifier)
          .invite(
            familyId: '10',
            mobileNumber: '9000000001',
            permission: PermissionLevel.view,
          );
      container
          .read(sosDemoProvider.notifier)
          .record(category: SosCategory.medical, audience: 'All');
      container
          .read(appPreferencesProvider.notifier)
          .setNotification(NotificationPreference.general, false);
      await tester.pumpAndSettle();
      expect(
        find.text('1 demo invitation · 1 SOS demo run'),
        findsOneWidget,
      );

      await _tap(tester, find.text('Reset demo data'));
      expect(find.text('Reset demo data?'), findsOneWidget);
      await _tap(tester, find.text('Cancel'));
      expect(container.read(demoFamilyProvider), hasLength(1));

      await _tap(tester, find.text('Reset demo data'));
      await _tap(tester, find.text('Reset'));

      expect(find.text('Demo data cleared.'), findsOneWidget);
      expect(find.text('No demo data on this device'), findsOneWidget);
      expect(container.read(demoFamilyProvider), isEmpty);
      expect(container.read(sosDemoProvider), isEmpty);
      expect(store.values.keys, ['eyye24_local_preferences_1']);
      expect(
        container
            .read(appPreferencesProvider)
            .isEnabled(NotificationPreference.general),
        isFalse,
      );
    });
  });

  testWidgets('an unknown legal document shows an unavailable state', (
    tester,
  ) async {
    await _start(tester, _app(initial: '/settings/legal/nope'));

    expect(find.text('This document is not available.'), findsOneWidget);
  });

  testWidgets('legal pages are labelled as drafts', (tester) async {
    await _start(tester, _app(initial: '/settings/legal/privacy'));

    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.textContaining('not the binding document'), findsOneWidget);
  });
}
