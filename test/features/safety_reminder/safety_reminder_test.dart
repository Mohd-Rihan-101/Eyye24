import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/core/widgets/app_button.dart';
import 'package:eyye24_app/core/widgets/app_selectable_chip.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_controller.dart';
import 'package:eyye24_app/features/auth/presentation/providers/auth_session_state.dart';
import 'package:eyye24_app/features/home/presentation/widgets/safety_reminder_card.dart';
import 'package:eyye24_app/features/safety_reminder/data/safety_reminder_local_store.dart';
import 'package:eyye24_app/features/safety_reminder/data/safety_reminder_remote_data_source.dart';
import 'package:eyye24_app/features/safety_reminder/domain/safety_reminder.dart';
import 'package:eyye24_app/features/safety_reminder/presentation/providers/safety_reminder_controller.dart';
import 'package:eyye24_app/features/safety_reminder/presentation/screens/safety_reminder_screen.dart';

import '../../support/demo_test_doubles.dart';
import '../family/family_test_doubles.dart';
import 'safety_reminder_test_doubles.dart';

List<Override> _overrides(
  FakeSafetyReminderRemote remote, {
  FakeLocalStore? store,
  FakeConnectivitySignal? connectivity,
  bool authenticated = true,
}) => [
  ...familyTestOverrides(
    FakeFamilyRemoteDataSource(),
    authenticated: authenticated,
  ),
  localStoreProvider.overrideWithValue(store ?? FakeLocalStore()),
  ...safetyReminderOverrides(remote, connectivity: connectivity),
];

ProviderContainer _container(
  FakeSafetyReminderRemote remote, {
  FakeLocalStore? store,
  FakeConnectivitySignal? connectivity,
  bool authenticated = true,
}) {
  final container = ProviderContainer(
    overrides: _overrides(
      remote,
      store: store,
      connectivity: connectivity,
      authenticated: authenticated,
    ),
  );
  addTearDown(container.dispose);
  // Keep the provider alive between reads, like Home does.
  container.listen(safetyReminderProvider, (_, _) {});
  return container;
}

SafetyReminderState _value(ProviderContainer c) =>
    c.read(safetyReminderProvider).requireValue;

String? _storedPending(FakeLocalStore store) => store.values.entries
    .where((e) => e.key.contains('pending_checkin'))
    .map((e) => e.value)
    .firstOrNull;

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  group('domain', () {
    test('formatCheckInTime labels today/tomorrow in 12-hour time', () {
      final now = DateTime(2026, 10, 7, 9, 0);
      expect(
        formatCheckInTime(DateTime(2026, 10, 7, 18, 5), now: now),
        'Today, 6:05 PM',
      );
      expect(
        formatCheckInTime(DateTime(2026, 10, 8, 0, 30), now: now),
        'Tomorrow, 12:30 AM',
      );
    });

    test('statusAt moves ok -> due -> missed on the SERVER clock', () {
      final next = DateTime(2026, 12, 21, 22);
      final reminder = SafetyReminder(
        enabled: true,
        interval: ReminderInterval.twelveHours,
        status: SafetyReminderStatus.ok,
        nextCheckInAt: next,
        // The device is 10 minutes behind the server.
        clockOffset: const Duration(minutes: 10),
      );
      expect(
        reminder.statusAt(next.subtract(const Duration(minutes: 11))),
        SafetyReminderStatus.ok,
      );
      // 21:51 on the device is 22:01 on the server.
      expect(
        reminder.statusAt(next.subtract(const Duration(minutes: 9))),
        SafetyReminderStatus.due,
      );
      expect(
        reminder.statusAt(next.add(const Duration(minutes: 51))),
        SafetyReminderStatus.missed,
      );
      // Never moves back below what the server said.
      final missed = reminder.copyWith(status: SafetyReminderStatus.missed);
      expect(
        missed.statusAt(next.subtract(const Duration(hours: 1))),
        SafetyReminderStatus.missed,
      );
    });

    test('cache round trip keeps every field', () {
      final reminder = SafetyReminder(
        enabled: true,
        interval: ReminderInterval.sixHours,
        status: SafetyReminderStatus.due,
        nextCheckInAt: DateTime.utc(2026, 12, 21, 22).toLocal(),
        lastCheckInAt: DateTime.utc(2026, 12, 21, 16).toLocal(),
        missedAlertSentAt: DateTime.utc(2026, 12, 21, 23).toLocal(),
        graceMinutes: 60,
        clockOffset: const Duration(seconds: -3),
      );
      final copy = SafetyReminder.fromCacheJson(reminder.toCacheJson());
      expect(copy.toCacheJson(), reminder.toCacheJson());
    });

    test('cache keeps "configured"; an older cached copy without it still '
        'loads', () {
      for (final configured in [true, false, null]) {
        final reminder = serverReminder(enabled: false, configured: configured);
        final copy = SafetyReminder.fromCacheJson(reminder.toCacheJson());
        expect(copy.configured, configured);
      }
      final old = serverReminder(enabled: false).toCacheJson()
        ..remove('configured');
      final copy = SafetyReminder.fromCacheJson(old);
      expect(copy.configured, isNull);
      expect(copy.isConfigured, isFalse);
      expect(
        () => SafetyReminder.fromCacheJson({...old, 'configured': 'yes'}),
        throwsFormatException,
      );
    });

    test('isConfigured: the flag when sent, else the old guess', () {
      expect(
        serverReminder(configured: false, enabled: false).isConfigured,
        isFalse,
      );
      expect(
        serverReminder(configured: true, enabled: false).isConfigured,
        isTrue,
      );
      expect(serverReminder(configured: true).isConfigured, isTrue);
      expect(serverReminder(enabled: false).isConfigured, isFalse);
      expect(
        serverReminder(
          enabled: false,
          last: DateTime(2026, 12, 20),
        ).isConfigured,
        isTrue,
      );
      expect(serverReminder().isConfigured, isTrue);
    });
  });

  group('SafetyReminderController', () {
    test('loads the server state; signed out loads nothing', () async {
      final remote = FakeSafetyReminderRemote(reminder: serverReminder());
      final c = _container(remote);
      final state = await c.read(safetyReminderProvider.future);
      expect(state.reminder!.enabled, isTrue);
      expect(state.reminder!.isConfigured, isTrue);
      expect(state.isStale, isFalse);

      final signedOutRemote = FakeSafetyReminderRemote();
      final signedOut = _container(signedOutRemote, authenticated: false);
      final empty = await signedOut.read(safetyReminderProvider.future);
      expect(empty.reminder, isNull);
      expect(signedOutRemote.fetchCalls, 0);
    });

    test('after a restart without a connection, the last server copy is '
        'shown as stale (never "not set up")', () async {
      final store = FakeLocalStore();
      final remote = FakeSafetyReminderRemote(reminder: serverReminder());
      await _container(
        remote,
        store: store,
      ).read(safetyReminderProvider.future);

      final offlineRemote = FakeSafetyReminderRemote()..failFetch.add(offline);
      final restarted = _container(offlineRemote, store: store);
      final state = await restarted.read(safetyReminderProvider.future);
      expect(state.isStale, isTrue);
      expect(state.reminder!.enabled, isTrue);
      expect(state.reminder!.isConfigured, isTrue);
    });

    test('offline with nothing cached is an error (Retry), and Retry '
        'loads', () async {
      final remote = FakeSafetyReminderRemote(reminder: serverReminder())
        ..failFetch.add(offline);
      final c = _container(remote);
      await expectLater(
        c.read(safetyReminderProvider.future),
        throwsA(isA<NetworkException>()),
      );
      await c.read(safetyReminderProvider.notifier).refresh();
      expect(_value(c).reminder!.enabled, isTrue);
    });

    test('404: not available, no fake data, actions refuse', () async {
      final remote = FakeSafetyReminderRemote()..failFetch.add(notDeployed);
      final c = _container(remote);
      final state = await c.read(safetyReminderProvider.future);
      expect(state.notAvailable, isTrue);
      expect(state.reminder, isNull);

      final notifier = c.read(safetyReminderProvider.notifier);
      final save = await notifier.save(
        enabled: true,
        interval: ReminderInterval.sixHours,
      );
      final checkIn = await notifier.checkIn();
      expect(save.outcome, SafetyReminderOutcome.notAvailable);
      expect(checkIn.outcome, SafetyReminderOutcome.notAvailable);
      expect(remote.updates, isEmpty);
      expect(remote.checkInUuids, isEmpty);
    });

    test('401 ends the session', () async {
      final remote = FakeSafetyReminderRemote()..failFetch.add(expired);
      final c = _container(remote);
      await expectLater(
        c.read(safetyReminderProvider.future),
        throwsA(isA<UnauthorizedException>()),
      );
      await _settle();
      await _settle();
      expect(
        c.read(authSessionProvider).status,
        AuthSessionStatus.unauthenticated,
      );
    });

    test('save is optimistic, then takes the server state', () async {
      final remote = FakeSafetyReminderRemote();
      final c = _container(remote);
      await c.read(safetyReminderProvider.future);
      remote.updateGate = Completer<void>();

      final saving = c
          .read(safetyReminderProvider.notifier)
          .save(enabled: true, interval: ReminderInterval.sixHours);
      var state = _value(c);
      expect(state.isSaving, isTrue);
      expect(state.reminder!.enabled, isTrue);
      expect(state.reminder!.interval, ReminderInterval.sixHours);

      remote.updateGate!.complete();
      final result = await saving;
      state = _value(c);
      expect(result.outcome, SafetyReminderOutcome.saved);
      expect(state.isSaving, isFalse);
      expect(state.reminder!.nextCheckInAt, isNotNull);
      expect(remote.updates.single, (
        enabled: true,
        interval: ReminderInterval.sixHours,
      ));
    });

    test('configured true + disabled loads as a saved, switched-off '
        'reminder, also from the cache after a restart', () async {
      final store = FakeLocalStore();
      final remote = FakeSafetyReminderRemote(
        reminder: serverReminder(
          enabled: false,
          configured: true,
          interval: ReminderInterval.sixHours,
        ),
      );
      var c = _container(remote, store: store);
      var state = await c.read(safetyReminderProvider.future);
      expect(state.reminder!.enabled, isFalse);
      expect(state.reminder!.isConfigured, isTrue);
      expect(state.reminder!.interval, ReminderInterval.sixHours);

      c.dispose();
      remote.failFetch.add(offline);
      c = _container(remote, store: store);
      state = await c.read(safetyReminderProvider.future);
      expect(state.isStale, isTrue);
      expect(state.reminder!.configured, isTrue);
      expect(state.reminder!.isConfigured, isTrue);
    });

    test('first save (configured false) is optimistically configured; '
        'turning it off keeps it configured', () async {
      final remote = FakeSafetyReminderRemote(
        reminder: serverReminder(enabled: false, configured: false),
      );
      final c = _container(remote);
      await c.read(safetyReminderProvider.future);
      expect(_value(c).reminder!.isConfigured, isFalse);

      remote.updateGate = Completer<void>();
      final notifier = c.read(safetyReminderProvider.notifier);
      var saving = notifier.save(
        enabled: true,
        interval: ReminderInterval.twelveHours,
      );
      expect(_value(c).reminder!.configured, isTrue);
      remote.updateGate!.complete();
      await saving;
      expect(_value(c).reminder!.isConfigured, isTrue);

      remote.updateGate = Completer<void>();
      saving = notifier.save(
        enabled: false,
        interval: ReminderInterval.twelveHours,
      );
      expect(_value(c).reminder!.enabled, isFalse);
      expect(_value(c).reminder!.isConfigured, isTrue);
      remote.updateGate!.complete();
      expect((await saving).outcome, SafetyReminderOutcome.saved);
      expect(_value(c).reminder!.enabled, isFalse);
      expect(_value(c).reminder!.isConfigured, isTrue);
    });

    test('a failed first save rolls back to configured false', () async {
      final remote = FakeSafetyReminderRemote(
        reminder: serverReminder(enabled: false, configured: false),
      )..failUpdate.add(offline);
      final c = _container(remote);
      await c.read(safetyReminderProvider.future);
      await c
          .read(safetyReminderProvider.notifier)
          .save(enabled: true, interval: ReminderInterval.sixHours);
      expect(_value(c).reminder!.configured, isFalse);
      expect(_value(c).reminder!.isConfigured, isFalse);
    });

    test('field missing: the optimistic save does not invent it', () async {
      final remote = FakeSafetyReminderRemote()..updateGate = Completer();
      final c = _container(remote);
      await c.read(safetyReminderProvider.future);
      final saving = c
          .read(safetyReminderProvider.notifier)
          .save(enabled: true, interval: ReminderInterval.sixHours);
      expect(_value(c).reminder!.configured, isNull);
      remote.updateGate!.complete();
      await saving;
      expect(_value(c).reminder!.configured, isNull);
      expect(_value(c).reminder!.isConfigured, isTrue);
    });

    for (final (name, error, outcome) in [
      ('offline', offline as Object, SafetyReminderOutcome.offline),
      (
        '422',
        const ValidationException('The selected interval hours is invalid.'),
        SafetyReminderOutcome.invalid,
      ),
      (
        '500',
        const ServerException('Server error', statusCode: 500),
        SafetyReminderOutcome.failed,
      ),
    ]) {
      test('save failure ($name) rolls back', () async {
        final remote = FakeSafetyReminderRemote()..failUpdate.add(error);
        final c = _container(remote);
        await c.read(safetyReminderProvider.future);

        final result = await c
            .read(safetyReminderProvider.notifier)
            .save(enabled: true, interval: ReminderInterval.sixHours);

        expect(result.outcome, outcome);
        final state = _value(c);
        expect(state.isSaving, isFalse);
        expect(state.reminder!.enabled, isFalse);
        expect(state.reminder!.isConfigured, isFalse);
      });
    }

    test('check-in is optimistic with one uuid per press', () async {
      final remote = FakeSafetyReminderRemote(reminder: serverReminder());
      final store = FakeLocalStore();
      final c = _container(remote, store: store);
      await c.read(safetyReminderProvider.future);
      remote.checkInGate = Completer<void>();

      final notifier = c.read(safetyReminderProvider.notifier);
      final pressing = notifier.checkIn();
      var state = _value(c);
      expect(state.isCheckingIn, isTrue);
      expect(state.reminder!.lastCheckInAt, isNotNull);
      // Saved on the phone before the request goes out.
      await _settle();
      expect(_storedPending(store), contains(remote.checkInUuids.single));

      remote.checkInGate!.complete();
      expect((await pressing).outcome, SafetyReminderOutcome.checkedIn);
      state = _value(c);
      expect(state.isCheckingIn, isFalse);
      expect(state.pendingCheckIn, isNull);
      expect(_storedPending(store), isNull);

      remote.checkInGate = null;
      expect(
        (await notifier.checkIn()).outcome,
        SafetyReminderOutcome.checkedIn,
      );
      expect(remote.checkInUuids, hasLength(2));
      expect(remote.checkInUuids.toSet(), hasLength(2));
      expect(remote.checkInUuids.every(isUuidV4), isTrue);
    });

    test('offline check-in is queued and retried with the SAME uuid', () async {
      final connectivity = FakeConnectivitySignal();
      final store = FakeLocalStore();
      final previous = serverReminder(last: DateTime(2026, 12, 20, 8));
      final remote = FakeSafetyReminderRemote(reminder: previous)
        // The retry policy makes 3 attempts.
        ..failCheckIn.addAll([offline, offline, offline]);
      final c = _container(remote, store: store, connectivity: connectivity);
      await c.read(safetyReminderProvider.future);

      final result = await c.read(safetyReminderProvider.notifier).checkIn();

      expect(result.outcome, SafetyReminderOutcome.queued);
      expect(remote.checkInUuids, hasLength(3));
      expect(remote.checkInUuids.toSet(), hasLength(1));
      final uuid = remote.checkInUuids.first;
      var state = _value(c);
      expect(state.pendingCheckIn!.uuid, uuid);
      // Rolled back: nothing is recorded yet.
      expect(state.reminder!.lastCheckInAt, previous.lastCheckInAt);
      expect(_storedPending(store), contains(uuid));

      // Back online: sent again with the same uuid.
      connectivity.controller.add(true);
      await _settle();
      await _settle();
      await _settle();
      state = _value(c);
      expect(remote.checkInUuids.last, uuid);
      expect(state.pendingCheckIn, isNull);
      expect(state.reminder!.lastCheckInAt, isNot(previous.lastCheckInAt));
      expect(_storedPending(store), isNull);
    });

    test('a lost response: pressing again reuses the queued uuid and the '
        'replay answer clears the queue', () async {
      final remote = _LostResponseRemote(reminder: serverReminder());
      final c = _container(remote);
      await c.read(safetyReminderProvider.future);
      final notifier = c.read(safetyReminderProvider.notifier);

      // 1st press: the server records it, the response is lost x3.
      expect((await notifier.checkIn()).outcome, SafetyReminderOutcome.queued);
      final uuid = remote.checkInUuids.first;
      // 2nd press reuses the uuid: 200 replay.
      final retry = await notifier.checkIn();
      expect(retry.outcome, SafetyReminderOutcome.alreadyCheckedIn);
      expect(remote.checkInUuids.toSet(), {uuid});
      expect(_value(c).pendingCheckIn, isNull);
    });

    test('a queued check-in survives a restart and is sent with its '
        'uuid', () async {
      final store = FakeLocalStore();
      final first = FakeSafetyReminderRemote(reminder: serverReminder())
        ..failCheckIn.addAll([offline, offline, offline]);
      final c1 = _container(first, store: store);
      await c1.read(safetyReminderProvider.future);
      await c1.read(safetyReminderProvider.notifier).checkIn();
      final uuid = first.checkInUuids.first;
      c1.dispose();

      final second = FakeSafetyReminderRemote(reminder: serverReminder());
      final c2 = _container(second, store: store);
      final state = await c2.read(safetyReminderProvider.future);
      expect(state.pendingCheckIn!.uuid, uuid);
      await _settle();
      await _settle();
      await _settle();
      expect(second.checkInUuids, [uuid]);
      expect(_value(c2).pendingCheckIn, isNull);
      expect(_storedPending(store), isNull);
    });

    test('409: reminder off, check-in dropped, state reloaded', () async {
      final remote = FakeSafetyReminderRemote(reminder: serverReminder())
        ..failCheckIn.add(reminderOff);
      final c = _container(remote);
      await c.read(safetyReminderProvider.future);
      remote.reminder = serverReminder(enabled: false);

      final result = await c.read(safetyReminderProvider.notifier).checkIn();

      expect(result.outcome, SafetyReminderOutcome.reminderOff);
      expect(result.message, 'Safety reminder is off.');
      final state = _value(c);
      expect(state.reminder!.enabled, isFalse);
      expect(state.pendingCheckIn, isNull);
      await _settle();
      expect(remote.fetchCalls, 2);
    });

    test('422: rolled back and not queued', () async {
      final previous = serverReminder(last: DateTime(2026, 12, 20, 8));
      final remote = FakeSafetyReminderRemote(reminder: previous)
        ..failCheckIn.add(const ValidationException('Invalid.'));
      final store = FakeLocalStore();
      final c = _container(remote, store: store);
      await c.read(safetyReminderProvider.future);

      final result = await c.read(safetyReminderProvider.notifier).checkIn();

      expect(result.outcome, SafetyReminderOutcome.invalid);
      expect(remote.checkInUuids, hasLength(1));
      final state = _value(c);
      expect(state.reminder!.lastCheckInAt, previous.lastCheckInAt);
      expect(state.pendingCheckIn, isNull);
      expect(_storedPending(store), isNull);
    });

    test('404 on check-in switches to "not available"', () async {
      final remote = FakeSafetyReminderRemote(reminder: serverReminder())
        ..failCheckIn.add(notDeployed);
      final c = _container(remote);
      await c.read(safetyReminderProvider.future);
      final result = await c.read(safetyReminderProvider.notifier).checkIn();
      expect(result.outcome, SafetyReminderOutcome.notAvailable);
      expect(_value(c).notAvailable, isTrue);
    });

    test('refreshOnResume reloads at most every 30 seconds', () async {
      var now = DateTime(2026, 12, 21, 10);
      final remote = FakeSafetyReminderRemote(reminder: serverReminder());
      final container = ProviderContainer(
        overrides: [
          ..._overrides(remote),
          safetyReminderClockProvider.overrideWithValue(() => now),
        ],
      );
      addTearDown(container.dispose);
      container.listen(safetyReminderProvider, (_, _) {});
      await container.read(safetyReminderProvider.future);
      final notifier = container.read(safetyReminderProvider.notifier);

      await notifier.refreshOnResume();
      expect(remote.fetchCalls, 1);
      now = now.add(const Duration(seconds: 31));
      await notifier.refreshOnResume();
      expect(remote.fetchCalls, 2);
    });
  });

  group('screen', () {
    Future<ProviderContainer> pumpScreen(
      WidgetTester tester,
      FakeSafetyReminderRemote remote,
    ) async {
      // Tall enough that the notices under the status card are built
      // (the small-screen test sets its own size).
      if (tester.view.physicalSize == const Size(2400, 1800)) {
        tester.view.physicalSize = const Size(800, 2000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
      }
      final container = ProviderContainer(overrides: _overrides(remote));
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const SafetyReminderScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('first setup: controls, "Not set", fits a small screen, no '
        '"kept in the app" notice', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpScreen(tester, FakeSafetyReminderRemote());

      expect(
        find.text('Stay connected with regular check-ins.'),
        findsOneWidget,
      );
      expect(find.text('Enable Safety Reminder'), findsOneWidget);
      expect(find.text('Every 6 hours'), findsOneWidget);
      expect(find.text('Every 12 hours'), findsOneWidget);
      expect(find.text('Every 24 hours'), findsOneWidget);
      expect(find.text('Not set'), findsOneWidget);
      expect(find.text('Save Reminder'), findsOneWidget);
      expect(find.textContaining('kept in the app'), findsNothing);
      expect(find.textContaining('not sent yet'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    bool switchValue(WidgetTester tester) =>
        tester.widget<Switch>(find.byType(Switch)).value;

    ReminderInterval selectedInterval(WidgetTester tester) {
      final chip = tester
          .widgetList<AppSelectableChip>(find.byType(AppSelectableChip))
          .singleWhere((c) => c.selected);
      return ReminderInterval.values.singleWhere((i) => i.label == chip.label);
    }

    testWidgets('configured true + disabled: switch OFF with the saved '
        'interval, "Off" not "Not set", nothing to save', (tester) async {
      await pumpScreen(
        tester,
        FakeSafetyReminderRemote(
          reminder: serverReminder(
            enabled: false,
            configured: true,
            interval: ReminderInterval.sixHours,
          ),
        ),
      );
      expect(switchValue(tester), isFalse);
      expect(selectedInterval(tester), ReminderInterval.sixHours);
      expect(find.text('Off'), findsOneWidget);
      expect(find.text('Not set'), findsNothing);
      final save = tester.widget<AppButton>(
        find.widgetWithText(AppButton, 'Save Reminder'),
      );
      expect(save.onPressed, isNull);
    });

    testWidgets('configured false: first setup, switch starts ON', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        FakeSafetyReminderRemote(
          reminder: serverReminder(enabled: false, configured: false),
        ),
      );
      expect(switchValue(tester), isTrue);
      expect(find.text('Not set'), findsOneWidget);
    });

    testWidgets('configured true + enabled: switch ON, "Active"', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        FakeSafetyReminderRemote(reminder: serverReminder(configured: true)),
      );
      expect(switchValue(tester), isTrue);
      expect(selectedInterval(tester), ReminderInterval.twelveHours);
      expect(find.text('Active'), findsOneWidget);
    });

    testWidgets('field missing, off without history: first setup as before', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        FakeSafetyReminderRemote(reminder: serverReminder(enabled: false)),
      );
      expect(switchValue(tester), isTrue);
      expect(find.text('Not set'), findsOneWidget);
    });

    testWidgets('404: friendly "not available yet", no controls', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        FakeSafetyReminderRemote()..failFetch.add(notDeployed),
      );
      expect(find.text("Safety Reminder isn't available yet"), findsOneWidget);
      expect(find.text('Save Reminder'), findsNothing);
      expect(find.text('Enable Safety Reminder'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('load error: Retry loads the reminder', (tester) async {
      final remote = FakeSafetyReminderRemote(reminder: serverReminder())
        ..failFetch.add(offline);
      await pumpScreen(tester, remote);
      expect(find.textContaining("You're offline"), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Every 12 hours'), findsWidgets);
    });

    testWidgets('active reminder: check in shows the server result', (
      tester,
    ) async {
      final remote = FakeSafetyReminderRemote(reminder: serverReminder());
      final c = await pumpScreen(tester, remote);

      expect(find.text('Active'), findsOneWidget);
      expect(
        find.textContaining('If you do not respond within 60'),
        findsOneWidget,
      );
      final button = find.text("I'm Safe — Check In");
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(find.text("Checked in. You're marked safe."), findsOneWidget);
      expect(remote.checkInUuids, hasLength(1));
      expect(_value(c).reminder!.lastCheckInAt, isNotNull);
    });

    testWidgets('missed: warning, "Check In Now", circle-alerted wording', (
      tester,
    ) async {
      final remote = FakeSafetyReminderRemote(
        reminder: serverReminder(
          next: DateTime.now().subtract(const Duration(hours: 2)),
          status: SafetyReminderStatus.missed,
          missedAlertSentAt: DateTime.now().subtract(const Duration(hours: 1)),
        ),
      );
      await pumpScreen(tester, remote);
      expect(find.text('Missed'), findsOneWidget);
      expect(find.text('Check In Now'), findsOneWidget);
      expect(
        find.textContaining('Your Safe Circle was alerted'),
        findsOneWidget,
      );
    });

    testWidgets('queued check-in: says it will be sent later', (tester) async {
      final remote = FakeSafetyReminderRemote(reminder: serverReminder())
        ..failCheckIn.addAll([offline, offline, offline]);
      await pumpScreen(tester, remote);
      final button = find.text("I'm Safe — Check In");
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(
        find.textContaining("will be sent when you're back online"),
        findsWidgets,
      );
      expect(find.text('Send Check-In Again'), findsOneWidget);
    });

    testWidgets('save failure: snackbar and the old settings come back', (
      tester,
    ) async {
      final remote = FakeSafetyReminderRemote()..failUpdate.add(offline);
      final c = await pumpScreen(tester, remote);
      await tester.tap(find.text('Save Reminder'));
      await tester.pumpAndSettle();
      expect(
        find.text("You're offline. Your reminder was not saved."),
        findsOneWidget,
      );
      expect(_value(c).reminder!.enabled, isFalse);
    });
  });

  group('Home card', () {
    Future<void> pumpCard(
      WidgetTester tester,
      AsyncValue<SafetyReminderState> state, {
      VoidCallback? onRetry,
    }) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: SafetyReminderCard(
            state: state,
            onSetReminder: () {},
            onRetry: onRetry,
          ),
        ),
      ),
    );

    testWidgets('a saved reminder shows interval and next check-in, never '
        '"Set your first reminder"', (tester) async {
      await pumpCard(
        tester,
        AsyncData(SafetyReminderState(reminder: serverReminder())),
      );
      expect(
        find.textContaining('Every 12 hours · Next check-in'),
        findsOneWidget,
      );
      expect(find.text('Set your first reminder'), findsNothing);
      expect(find.text('Edit Reminder'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
    });

    testWidgets('turned off (with history) and never set up', (tester) async {
      await pumpCard(
        tester,
        AsyncData(
          SafetyReminderState(
            reminder: serverReminder(
              enabled: false,
              last: DateTime(2026, 12, 20),
            ),
          ),
        ),
      );
      expect(find.text('Reminder is turned off'), findsOneWidget);

      await pumpCard(
        tester,
        AsyncData(
          SafetyReminderState(reminder: serverReminder(enabled: false)),
        ),
      );
      expect(find.text('Set your first reminder'), findsOneWidget);
      expect(find.text('Set Reminder'), findsOneWidget);
    });

    testWidgets('"configured": false, true + disabled, true + enabled, '
        'missing', (tester) async {
      Future<void> pumpReminder(SafetyReminder reminder) =>
          pumpCard(tester, AsyncData(SafetyReminderState(reminder: reminder)));

      await pumpReminder(serverReminder(enabled: false, configured: false));
      expect(find.text('Set your first reminder'), findsOneWidget);
      expect(find.text('Set Reminder'), findsOneWidget);

      // Saved, then turned off, never checked in: not "first reminder".
      await pumpReminder(serverReminder(enabled: false, configured: true));
      expect(find.text('Reminder is turned off'), findsOneWidget);
      expect(find.text('Set your first reminder'), findsNothing);
      expect(find.text('Edit Reminder'), findsOneWidget);
      expect(find.text('Active'), findsNothing);

      await pumpReminder(serverReminder(configured: true));
      expect(
        find.textContaining('Every 12 hours · Next check-in'),
        findsOneWidget,
      );
      expect(find.text('Edit Reminder'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);

      // Older backend: the previous guess.
      await pumpReminder(serverReminder(enabled: false));
      expect(find.text('Set your first reminder'), findsOneWidget);
    });

    testWidgets('loading, error with Retry, not available, offline copy', (
      tester,
    ) async {
      await pumpCard(tester, const AsyncLoading());
      expect(find.text('Loading your reminder…'), findsOneWidget);
      expect(find.text('Set your first reminder'), findsNothing);

      var retried = false;
      await pumpCard(
        tester,
        AsyncError(offline, StackTrace.empty),
        onRetry: () => retried = true,
      );
      expect(find.text("Couldn't load your reminder"), findsOneWidget);
      await tester.tap(find.text('Retry'));
      expect(retried, isTrue);

      await pumpCard(
        tester,
        const AsyncData(SafetyReminderState.unavailable()),
      );
      expect(find.text("Safety Reminder isn't available yet"), findsOneWidget);

      await pumpCard(
        tester,
        AsyncData(
          SafetyReminderState(reminder: serverReminder(), isStale: true),
        ),
      );
      expect(find.textContaining('(offline)'), findsOneWidget);
    });

    testWidgets('due and queued states', (tester) async {
      await pumpCard(
        tester,
        AsyncData(
          SafetyReminderState(
            reminder: serverReminder(
              next: DateTime.now().subtract(const Duration(minutes: 5)),
            ),
          ),
        ),
      );
      expect(find.text('Check-in due now'), findsOneWidget);
      expect(find.text('Check-in due'), findsOneWidget);

      await pumpCard(
        tester,
        AsyncData(
          SafetyReminderState(
            reminder: serverReminder(),
            pendingCheckIn: PendingCheckIn(
              uuid: testUuid,
              pressedAt: DateTime.now(),
            ),
          ),
        ),
      );
      expect(find.text('Check-in waiting to be sent'), findsOneWidget);
    });
  });
}

/// Records every check-in, but the first three responses are "lost"
/// (network error after the server stored it).
class _LostResponseRemote extends FakeSafetyReminderRemote {
  _LostResponseRemote({super.reminder});

  int _lost = 3;

  @override
  Future<SafetyCheckInResult> checkIn({required String checkInUuid}) async {
    final result = await super.checkIn(checkInUuid: checkInUuid);
    if (_lost > 0) {
      _lost--;
      throw offline;
    }
    return result;
  }
}
