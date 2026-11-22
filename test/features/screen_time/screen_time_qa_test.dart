import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/screen_time/data/screen_time_data_source.dart';
import 'package:eyye24_app/features/screen_time/data/screen_time_native_api.dart';
import 'package:eyye24_app/features/screen_time/domain/screen_time.dart';
import 'package:eyye24_app/features/screen_time/domain/screen_time_access.dart';
import 'package:eyye24_app/features/screen_time/presentation/providers/screen_time_providers.dart';
import 'package:eyye24_app/features/screen_time/presentation/screens/screen_time_screen.dart';

import '../../support/demo_test_doubles.dart';
import 'screen_time_test_doubles.dart';

/// Regression tests for the Screen Time QA audit (Android retention,
/// snapshot merge, restart persistence, withdraw race, stale labelling).

const _pkgs = ['com.whatsapp', 'com.google.android.youtube'];

/// One hour of WhatsApp on each of the last 7 days (today: 09:00–10:00).
EventsBuilder _hourEveryDay() {
  final b = EventsBuilder();
  for (var ago = 6; ago >= 0; ago--) {
    b.session(0, at(ago, 9), at(ago, 10));
  }
  return b;
}

RawUsageEvents _raw(EventsBuilder b, {required DateTime historyFrom}) =>
    RawUsageEvents(
      ownPackage: 'com.eyye24.app',
      homePackages: const {},
      packages: _pkgs,
      labels: const {'com.whatsapp': 'WhatsApp'},
      events: [
        // Android dropped everything before historyFrom.
        for (var i = 0; i < b.events.length; i += 4)
          if (b.events[i + 3] >= historyFrom.millisecondsSinceEpoch)
            ...b.events.sublist(i, i + 4),
      ],
      firstEventMs: historyFrom.millisecondsSinceEpoch,
    );

FakeLocalStore _consented() => FakeLocalStore()
  ..values[consentKey] = jsonEncode({
    'granted_at': DateTime(2026, 11, 10).toUtc().toIso8601String(),
  });

ProviderContainer _container(
  FakeLocalStore store,
  FakeAndroidUsageStatsApi api, {
  FakeScreenTimeSync? sync,
}) {
  final c = ProviderContainer(
    overrides: screenTimeOverrides(
      platform: ScreenTimePlatform.android,
      store: store,
      android: api,
      sync: sync,
    ),
  );
  addTearDown(c.dispose);
  c.listen(screenTimeControllerProvider, (_, _) {});
  return c;
}

Future<ScreenTimeState> _settle(ProviderContainer c) async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  await c.read(screenTimeControllerProvider.notifier).refresh();
  return c.read(screenTimeControllerProvider);
}

void main() {
  group('Android history retention', () {
    test('days before retained history are "no data", not zero; the day it '
        'starts in is partial; stats ignore unknown days', () async {
      // Android only kept events from 2 days ago at 09:30.
      final api = FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted)
        ..events = _raw(_hourEveryDay(), historyFrom: at(2, 9, 30));

      final report = await AndroidScreenTimeDataSource(api).loadReport(testNow);
      final days = report.week.days;

      expect(
        [for (final d in days) d.coverage],
        [
          DayCoverage.none,
          DayCoverage.none,
          DayCoverage.none,
          DayCoverage.none,
          DayCoverage.partial,
          DayCoverage.complete,
          DayCoverage.complete,
        ],
      );
      expect(report.week.daysWithData, hasLength(3));
      // The partial day's 09:00 resume was lost; its 10:00 pause is not
      // guessed into a session.
      expect(days[4].usage, Duration.zero);
      expect(report.week.lowest!.date, days[4].date);
      // Average over the 3 known days (0 + 60 + 60) / 3 = 40m — not / 7.
      expect(report.week.dailyAverage, const Duration(minutes: 40));
      expect(report.week.daysOverLimit(Duration.zero), 2);
    });

    test('a session open at the window\'s first midnight is counted (one day '
        'of look-back)', () async {
      final b = EventsBuilder()..session(0, at(7, 23, 30), at(6, 0, 20));
      final api = FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted)
        ..events = _raw(b, historyFrom: at(9, 0));

      final report = await AndroidScreenTimeDataSource(api).loadReport(testNow);

      expect(report.week.days.first.usage, const Duration(minutes: 20));
      expect(report.week.days.first.coverage, DayCoverage.complete);
    });

    test('no events at all -> every day unknown', () async {
      final api = FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted);
      final report = await AndroidScreenTimeDataSource(api).loadReport(testNow);
      expect(report.week.daysWithData, isEmpty);
      expect(report.week.highest, isNull);
      expect(report.week.dailyAverage, Duration.zero);
    });

    test('firstEventMs is read from the native payload', () {
      final raw = RawUsageEvents.fromMap({
        'events': [0, 0, 1, 5000],
        'firstEventMs': 1000,
      });
      expect(raw.historyStartMs, 1000);
      expect(
        RawUsageEvents.fromMap({
          'events': [0, 0, 1, 5000],
        }).historyStartMs,
        5000,
      );
    });
  });

  group('snapshot merge', () {
    DailyScreenTime day(int ago, int minutes, DayCoverage coverage) =>
        DailyScreenTime(
          weekday: DateTime(2026, 11, 22 - ago).weekday,
          date: DateTime(2026, 11, 22 - ago),
          usage: Duration(minutes: minutes),
          coverage: coverage,
          isToday: ago == 0,
        );

    ScreenTimeReport report(List<DailyScreenTime> days) => ScreenTimeReport(
      todayApps: const [],
      week: WeeklyScreenTime(days),
      generatedAt: testNow,
    );

    test('fills days the fresh read lost from better-covered saved days; '
        'never replaces today or a better fresh day', () {
      final fresh = report([
        day(2, 0, DayCoverage.none),
        day(1, 30, DayCoverage.partial),
        day(0, 10, DayCoverage.partial),
      ]);
      final saved = report([
        day(2, 50, DayCoverage.complete),
        day(1, 45, DayCoverage.complete),
        day(0, 99, DayCoverage.complete),
      ]);
      final merged = fresh.mergedWith(saved).week.days;
      expect([for (final d in merged) d.usage.inMinutes], [50, 45, 10]);
      expect(merged[1].isToday, isFalse);
      expect(merged.last.coverage, DayCoverage.partial);

      // A worse saved day never overwrites a fresh one.
      final back = saved.mergedWith(fresh).week.days;
      expect([for (final d in back) d.usage.inMinutes], [50, 45, 99]);
    });
  });

  group('persistence across restarts', () {
    test('a new app session keeps the saved days Android has since forgotten, '
        'and the daily limit', () async {
      final store = _consented();
      final api = FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted)
        ..events = _raw(_hourEveryDay(), historyFrom: at(30, 0));
      final first = _container(store, api);
      final s1 = await _settle(first);
      expect(s1.report!.week.daysWithData, hasLength(7));
      first
          .read(screenTimeSettingsProvider.notifier)
          .setDailyLimit(const Duration(hours: 2));
      await Future<void>.delayed(Duration.zero);
      first.dispose();

      // "Restart": new container, same device storage; Android now only
      // retains history from yesterday.
      api.events = _raw(_hourEveryDay(), historyFrom: at(1, 0));
      final second = _container(store, api);
      final s2 = await _settle(second);

      final days = s2.report!.week.days;
      expect(days.every((d) => d.coverage == DayCoverage.complete), isTrue);
      expect(days.every((d) => d.usage == const Duration(hours: 1)), isTrue);
      expect(s2.isStale, isFalse);
      // The limit restores asynchronously once the provider is first read.
      second.read(screenTimeSettingsProvider);
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(
        second.read(screenTimeSettingsProvider).dailyLimit,
        const Duration(hours: 2),
      );
    });
  });

  group('withdraw race', () {
    test('withdrawing consent while a read is in flight: the read neither '
        'saves a snapshot nor uploads', () async {
      final store = _consented();
      final gate = Completer<RawUsageEvents>();
      final api = _GatedApi(gate);
      final sync = FakeScreenTimeSync();
      final c = _container(store, api, sync: sync);
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      // The ordinary first read already finished (and uploaded); only the
      // gated read below is under test.
      sync.uploads.clear();
      api.gated = true;
      final inFlight = c.read(screenTimeControllerProvider.notifier).refresh();
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }

      await c.read(screenTimeControllerProvider.notifier).withdrawConsent();
      gate.complete(_raw(_hourEveryDay(), historyFrom: at(30, 0)));
      await inFlight;

      expect(store.values, isNot(contains(snapshotKey)));
      expect(sync.uploads, isEmpty);
      expect(
        c.read(screenTimeControllerProvider).phase,
        ScreenTimePhase.consentRequired,
      );
    });
  });

  group('stale data from an earlier day', () {
    testWidgets('is labelled with its date, not as today', (tester) async {
      final store = _consented();
      // Saved yesterday at 20:00.
      final saved = ScreenTimeReport(
        todayApps: const [
          AppUsage(
            id: 'com.whatsapp',
            name: 'WhatsApp',
            category: AppUsageCategory.social,
            usage: Duration(minutes: 50),
          ),
        ],
        week: WeeklyScreenTime([
          for (var ago = 7; ago >= 1; ago--)
            DailyScreenTime(
              weekday: DateTime(2026, 11, 22 - ago).weekday,
              date: DateTime(2026, 11, 22 - ago),
              usage: const Duration(minutes: 50),
              isToday: ago == 1,
            ),
        ]),
        generatedAt: at(1, 20),
      );
      store.values[snapshotKey] = jsonEncode(saved.toJson());
      final api = FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted)
        ..queryError = const ScreenTimeUnavailableException();

      await tester.pumpWidget(
        ProviderScope(
          overrides: screenTimeOverrides(
            platform: ScreenTimePlatform.android,
            store: store,
            android: api,
          ),
          child: MaterialApp(
            theme: AppTheme.light,
            home: const ScreenTimeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Showing saved data from 21 Nov, 20:00'),
        findsOneWidget,
      );
      expect(find.text('Screen time on 21 Nov (saved)'), findsOneWidget);
      expect(find.text("Today's screen time"), findsNothing);
      expect(find.text('Used that day'), findsOneWidget);

      await tester.tap(find.text('This Week'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('weekly-selected-day')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      // The re-dated snapshot has no "today" day; nothing is marked today.
      expect(find.textContaining('(today)'), findsNothing);
    });
  });

  group('UI for unknown days', () {
    testWidgets('unknown days show "No data" and the coverage note', (
      tester,
    ) async {
      final api = FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted)
        ..events = _raw(_hourEveryDay(), historyFrom: at(2, 0));
      await tester.pumpWidget(
        ProviderScope(
          overrides: screenTimeOverrides(
            platform: ScreenTimePlatform.android,
            store: _consented(),
            android: api,
          ),
          child: MaterialApp(
            theme: AppTheme.light,
            home: const ScreenTimeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('This Week'));
      await tester.pumpAndSettle();

      final firstBar = find.byKey(const ValueKey('weekly-no-data-1'));
      await tester.scrollUntilVisible(
        firstBar,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      // 16 Nov 2026 (6 days ago) is a Monday: no history.
      await tester.ensureVisible(firstBar);
      await tester.pumpAndSettle();
      await tester.tap(firstBar);
      await tester.pumpAndSettle();
      expect(find.text('No data'), findsOneWidget);
      expect(
        find.text('Android no longer has usage history for this day'),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('weekly-coverage-note')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Based on 3 of 7 days'), findsOneWidget);
      expect(find.textContaining('of 3 days over your'), findsOneWidget);
    });
  });
}

class _GatedApi extends FakeAndroidUsageStatsApi {
  _GatedApi(this.gate) : super(access: ScreenTimeAccess.granted);

  final Completer<RawUsageEvents> gate;
  bool gated = false;

  @override
  Future<RawUsageEvents> queryUsageEvents(DateTime start, DateTime end) =>
      gated ? gate.future : super.queryUsageEvents(start, end);
}
