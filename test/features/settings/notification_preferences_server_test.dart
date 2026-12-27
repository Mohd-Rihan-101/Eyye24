import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/safety_reminder/presentation/providers/safety_alert_settings_controller.dart';
import 'package:eyye24_app/features/settings/presentation/providers/app_preferences_controller.dart';
import 'package:eyye24_app/features/settings/presentation/screens/notification_settings_screen.dart';

import '../../support/demo_test_doubles.dart';
import '../family/family_test_doubles.dart';
import '../notifications/notification_test_doubles.dart';
import '../safety_reminder/safety_reminder_test_doubles.dart';

const _serverDefaults = {
  'family_invitation': false,
  'join_request': true,
  'safety_reminder': true,
  'subscription_reminder': true,
};

class _Harness {
  _Harness({this.remote});

  /// Null = the preferences API is switched off (the default build).
  final FakeNotificationPreferencesRemoteDataSource? remote;
  final store = FakeLocalStore();
  final api = RecordingInterceptor();
  late ProviderContainer container;

  Future<void> pump(WidgetTester tester) async {
    // Tall enough that the whole (lazily built) settings list is on screen.
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      overrides: [
        ...familyTestOverrides(FakeFamilyRemoteDataSource()),
        localStoreProvider.overrideWithValue(store),
        // Any real HTTP request would be recorded (and blocked) here.
        recordApiCalls(api),
        notificationPreferencesRemoteDataSourceProvider.overrideWithValue(remote),
        // The separate loud-alert switches: feature off (see
        // safety_alert_settings_test.dart).
        safetyAlertSettingsRemoteDataSourceProvider.overrideWithValue(
          FakeSafetyAlertSettingsRemote(),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const NotificationSettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  AppPreferences get local => container.read(appPreferencesProvider);
}

Finder _tile(String title) => find.widgetWithText(MergeSemantics, title);

Switch _switch(WidgetTester tester, String title) => tester.widget<Switch>(
  find.descendant(of: _tile(title), matching: find.byType(Switch)),
);

Future<void> _tap(WidgetTester tester, String title) async {
  await tester.ensureVisible(find.text(title));
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
}

Finder get _error => find.byKey(const ValueKey('server-preferences-error'));

void main() {
  test('only the documented categories map to server keys', () {
    expect(NotificationPreference.familyInvitations.serverKey, 'family_invitation');
    expect(NotificationPreference.safetyReminders.serverKey, 'safety_reminder');
    expect(NotificationPreference.sosAlerts.serverKey, isNull);
    expect(NotificationPreference.general.serverKey, isNull);
  });

  testWidgets('flag off (default): every category stays local, the local-only '
      'note is shown, and no request is made', (tester) async {
    final h = _Harness();
    await h.pump(tester);

    expect(find.textContaining('saved on this device only. Until'), findsOneWidget);
    expect(_switch(tester, 'Family invitations').value, isTrue);

    await _tap(tester, 'Family invitations');

    expect(_switch(tester, 'Family invitations').value, isFalse);
    expect(
      h.local.isEnabled(NotificationPreference.familyInvitations),
      isFalse,
    );
    expect(h.api.requests, isEmpty);
  });

  group('flag on (fake server)', () {
    testWidgets('mapped categories show the server values, not the local '
        'ones; the note says which are synced', (tester) async {
      final remote = FakeNotificationPreferencesRemoteDataSource(
        Map.of(_serverDefaults),
      );
      final h = _Harness(remote: remote);
      await h.pump(tester);

      expect(remote.fetchCount, 1);
      expect(_switch(tester, 'Family invitations').value, isFalse);
      expect(_switch(tester, 'Safety reminders').value, isTrue);
      expect(
        find.textContaining('Family invitations and Safety reminders are '
            'saved to your account'),
        findsOneWidget,
      );
      expect(find.textContaining('saved on this device only. Until'), findsNothing);
      // Local state was not touched by the server values.
      expect(h.local.isEnabled(NotificationPreference.familyInvitations), isTrue);
    });

    testWidgets('changing a mapped category PATCHes only that key and shows '
        'the server-confirmed value; local storage is untouched', (tester) async {
      final remote = FakeNotificationPreferencesRemoteDataSource(
        Map.of(_serverDefaults),
      );
      final h = _Harness(remote: remote);
      await h.pump(tester);

      await _tap(tester, 'Family invitations');

      expect(remote.patches, [
        {'family_invitation': true},
      ]);
      expect(_switch(tester, 'Family invitations').value, isTrue);
      expect(h.store.values.keys.where((k) => k.contains('preferences')), isEmpty);
      expect(_error, findsNothing);
    });

    testWidgets('while a save is running the synced switches are disabled',
        (tester) async {
      final gate = Completer<void>();
      final remote = FakeNotificationPreferencesRemoteDataSource(
        Map.of(_serverDefaults),
      )..updateGate = gate.future;
      final h = _Harness(remote: remote);
      await h.pump(tester);

      await tester.ensureVisible(find.text('Safety reminders'));
      await tester.tap(find.text('Safety reminders'));
      await tester.pump();
      expect(_switch(tester, 'Family invitations').onChanged, isNull);
      expect(_switch(tester, 'Safety reminders').onChanged, isNull);
      // The unsynced categories stay usable.
      expect(_switch(tester, 'SOS alerts').onChanged, isNotNull);

      gate.complete();
      await tester.pumpAndSettle();
      expect(_switch(tester, 'Safety reminders').value, isFalse);
      expect(_switch(tester, 'Safety reminders').onChanged, isNotNull);
      expect(remote.patches, hasLength(1));
      expect(h.api.requests, isEmpty);
    });

    testWidgets('a rejected change (422) keeps the server value and shows the '
        'reason', (tester) async {
      final remote = FakeNotificationPreferencesRemoteDataSource(
        Map.of(_serverDefaults),
      )..updateError = const ValidationException('This preference cannot be changed.');
      final h = _Harness(remote: remote);
      await h.pump(tester);

      await _tap(tester, 'Safety reminders');

      expect(_switch(tester, 'Safety reminders').value, isTrue);
      expect(_error, findsOneWidget);
      expect(find.text('This preference cannot be changed.'), findsOneWidget);
    });

    testWidgets('a server error on save keeps the value and is reported',
        (tester) async {
      final remote = FakeNotificationPreferencesRemoteDataSource(
        Map.of(_serverDefaults),
      )..updateError = const ServerException('Server error.', statusCode: 500);
      final h = _Harness(remote: remote);
      await h.pump(tester);

      await _tap(tester, 'Family invitations');

      expect(_switch(tester, 'Family invitations').value, isFalse);
      expect(_error, findsOneWidget);
    });

    testWidgets('a failed load disables the synced switches, explains it, and '
        'Retry loads them', (tester) async {
      final remote = FakeNotificationPreferencesRemoteDataSource(
        Map.of(_serverDefaults),
      )..fetchError = const NetworkException('Unable to reach the server.');
      final h = _Harness(remote: remote);
      await h.pump(tester);

      expect(_switch(tester, 'Family invitations').onChanged, isNull);
      expect(find.text('Not available from the server'), findsNWidgets(2));
      expect(_error, findsOneWidget);

      remote.fetchError = null;
      await _tap(tester, 'Retry');

      expect(remote.fetchCount, 2);
      expect(_error, findsNothing);
      expect(_switch(tester, 'Family invitations').onChanged, isNotNull);
      expect(_switch(tester, 'Family invitations').value, isFalse);
    });

    testWidgets('a mapped key the server does not return is disabled, never '
        'guessed', (tester) async {
      final remote = FakeNotificationPreferencesRemoteDataSource({
        'family_invitation': true,
        'join_request': true,
      });
      final h = _Harness(remote: remote);
      await h.pump(tester);

      expect(_switch(tester, 'Safety reminders').onChanged, isNull);
      expect(find.text('Not available from the server'), findsOneWidget);
      expect(_switch(tester, 'Family invitations').onChanged, isNotNull);

      await _tap(tester, 'Safety reminders');
      expect(remote.patches, isEmpty);
    });

    testWidgets('SOS alerts and General updates stay local: no PATCH, local '
        'value saved, SOS warning shown', (tester) async {
      final remote = FakeNotificationPreferencesRemoteDataSource(
        Map.of(_serverDefaults),
      );
      final h = _Harness(remote: remote);
      await h.pump(tester);

      await _tap(tester, 'SOS alerts');
      await _tap(tester, 'General updates');

      expect(remote.patches, isEmpty);
      expect(h.local.isEnabled(NotificationPreference.sosAlerts), isFalse);
      expect(h.local.isEnabled(NotificationPreference.general), isFalse);
      expect(find.textContaining('SOS alerts are switched off'), findsOneWidget);
    });
  });
}
