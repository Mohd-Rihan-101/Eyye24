import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/screen_time/data/screen_time_data_source.dart';
import 'package:eyye24_app/features/screen_time/data/screen_time_native_api.dart';
import 'package:eyye24_app/features/screen_time/data/usage_event_aggregator.dart';
import 'package:eyye24_app/features/screen_time/domain/screen_time.dart';
import 'package:eyye24_app/features/screen_time/domain/screen_time_access.dart';

import 'screen_time_test_doubles.dart';

List<DateTime> _days(int count) => [
  for (var i = count - 1; i >= 0; i--) DateTime(2026, 11, 22 - i),
];

int _min(int minutes) => minutes * 60 * 1000;

void main() {
  group('UsageEventAggregator', () {
    test('resumed → paused is one foreground session', () {
      final b = EventsBuilder()..session(0, at(0, 9), at(0, 9, 30));
      final out = UsageEventAggregator.aggregate(
        events: b.events,
        dayStarts: _days(1),
        now: testNow,
      );
      expect(out.single, {0: _min(30)});
    });

    test('switching activities inside one app does not split or double '
        'count the session', () {
      final b = EventsBuilder()
        ..resume(0, at(0, 10), cls: 1)
        // Second activity resumes before the first pauses.
        ..resume(0, at(0, 10, 5), cls: 2)
        ..pause(0, at(0, 10, 6), cls: 1)
        ..pause(0, at(0, 10, 20), cls: 2);
      final out = UsageEventAggregator.aggregate(
        events: b.events,
        dayStarts: _days(1),
        now: testNow,
      );
      expect(out.single, {0: _min(20)});
    });

    test('screen off ends every open session', () {
      final b = EventsBuilder()
        ..resume(0, at(0, 11))
        ..screenOff(at(0, 11, 15))
        // Stale pause after the screen went off is ignored.
        ..pause(0, at(0, 13));
      final out = UsageEventAggregator.aggregate(
        events: b.events,
        dayStarts: _days(1),
        now: testNow,
      );
      expect(out.single, {0: _min(15)});
    });

    test('a session crossing midnight is split between the two days', () {
      final b = EventsBuilder()..session(0, at(1, 23, 40), at(0, 0, 25));
      final out = UsageEventAggregator.aggregate(
        events: b.events,
        dayStarts: _days(2),
        now: testNow,
      );
      expect(out[0], {0: _min(20)});
      expect(out[1], {0: _min(25)});
    });

    test('a session still open is counted up to now', () {
      final b = EventsBuilder()..resume(0, at(0, 14, 50));
      final out = UsageEventAggregator.aggregate(
        events: b.events,
        dayStarts: _days(1),
        now: testNow,
      );
      expect(out.single, {0: _min(10)});
    });

    test('a pause with no resume in range is ignored, not guessed', () {
      final b = EventsBuilder()..pause(0, at(0, 8));
      final out = UsageEventAggregator.aggregate(
        events: b.events,
        dayStarts: _days(1),
        now: testNow,
      );
      expect(out.single, isEmpty);
    });

    test('no events means no usage', () {
      final out = UsageEventAggregator.aggregate(
        events: const [],
        dayStarts: _days(7),
        now: testNow,
      );
      expect(out, hasLength(7));
      expect(out.every((d) => d.isEmpty), isTrue);
    });
  });

  group('AndroidScreenTimeDataSource', () {
    // 0 youtube, 1 eyye24 (own), 2 launcher, 3 systemui, 4 hidden app,
    // 5 game.
    const packages = [
      'com.google.android.youtube',
      'com.eyye24.app',
      'com.android.launcher3',
      'com.android.systemui',
      'com.example.hidden',
      'com.example.game',
    ];

    // History retained from well before the window unless told otherwise.
    RawUsageEvents raw(EventsBuilder b, {DateTime? historyFrom}) =>
        RawUsageEvents(
          firstEventMs:
              (historyFrom ?? DateTime(2026, 11, 1)).millisecondsSinceEpoch,
          ownPackage: 'com.eyye24.app',
          homePackages: const {'com.android.launcher3'},
          packages: packages,
          events: b.events,
          labels: const {
            'com.google.android.youtube': 'YouTube',
            'com.eyye24.app': 'EYYE24',
            'com.example.game': 'Puzzle',
          },
          categories: const {
            'com.google.android.youtube': 'video',
            'com.example.game': 'games',
          },
        );

    test('builds today and the 7-day report from real events, excluding '
        "EYYE24's own use, the launcher and system UI", () async {
      final b = EventsBuilder()
        ..session(0, at(0, 9), at(0, 10, 12)) // YouTube 72m today
        ..session(1, at(0, 10, 12), at(0, 10, 40)) // own app: excluded
        ..session(2, at(0, 10, 40), at(0, 11)) // launcher: excluded
        ..session(3, at(0, 11), at(0, 11, 5)) // system UI: excluded
        ..session(4, at(0, 12), at(0, 12, 9)) // hidden app 9m
        ..session(5, at(2, 20), at(2, 21, 30)); // game 90m, 2 days ago
      final api = FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted)
        ..events = raw(b);

      final report = await AndroidScreenTimeDataSource(api).loadReport(testNow);

      // Queried from local midnight 7 days ago (one day of look-back).
      expect(api.queries.single.$1, DateTime(2026, 11, 15)); // +1 day look-back
      expect(api.queries.single.$2, testNow);

      expect(report.isSample, isFalse);
      expect(report.generatedAt, testNow);
      expect(report.todayTotal, const Duration(minutes: 81));
      expect(
        [for (final a in report.todayApps) (a.name, a.usage.inMinutes)],
        [
          ('YouTube', 72),
          // Not visible to EYYE24 (package visibility): package name shown.
          ('com.example.hidden', 9),
        ],
      );
      expect(report.todayApps.first.category, AppUsageCategory.video);

      final days = report.week.days;
      expect(days, hasLength(7));
      expect(days.first.date, DateTime(2026, 11, 16));
      expect(days.last.isToday, isTrue);
      expect(days.last.weekday, DateTime.sunday);
      expect(
        [for (final d in days) d.usage.inMinutes],
        [0, 0, 0, 0, 90, 0, 81],
      );
      expect(days[4].apps.single.category, AppUsageCategory.games);
      expect(report.week.highest!.usage.inMinutes, 90);
    });

    test('surfaces revoked Usage Access as access denied', () async {
      final api = FakeAndroidUsageStatsApi(access: ScreenTimeAccess.denied);
      expect(
        AndroidScreenTimeDataSource(api).loadReport(testNow),
        throwsA(isA<ScreenTimeAccessDeniedException>()),
      );
    });
  });

  group('AppUsage.topWithOthers', () {
    AppUsage app(String id, int minutes, [int seconds = 0]) => AppUsage(
      id: id,
      name: id,
      category: AppUsageCategory.other,
      usage: Duration(minutes: minutes, seconds: seconds),
    );

    test('keeps the top apps and sums the rest without changing the total', () {
      final apps = [
        for (var i = 1; i <= 9; i++) app('a$i', i * 10),
        app('tiny', 0, 30),
      ];
      final rows = AppUsage.topWithOthers(apps, maxRows: 3);
      expect(rows.map((r) => r.id), ['a9', 'a8', 'a7', AppUsage.otherAppsId]);
      Duration sum(List<AppUsage> l) =>
          l.fold(Duration.zero, (s, a) => s + a.usage);
      expect(sum(rows), sum(apps));
    });

    test('apps under a minute go to Other apps', () {
      final rows = AppUsage.topWithOthers([app('big', 5), app('tiny', 0, 40)]);
      expect(rows.map((r) => r.id), ['big', AppUsage.otherAppsId]);
    });
  });

  group('native channel', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(screenTimeChannel, null));

    test(
      'a build without the native handler reports "not configured"',
      () async {
        // No mock handler -> MissingPluginException.
        expect(
          const MethodChannelAndroidUsageStatsApi().usageAccessStatus(),
          throwsA(isA<ScreenTimeNotConfiguredException>()),
        );
        expect(
          const MethodChannelIosFamilyControlsApi().authorizationStatus(),
          throwsA(isA<ScreenTimeNotConfiguredException>()),
        );
      },
    );

    test('maps PERMISSION_DENIED and parses the event payload', () async {
      messenger.setMockMethodCallHandler(screenTimeChannel, (call) async {
        if (call.method == 'usageAccessStatus') return 'granted';
        final args = call.arguments as Map;
        if (args['startMs'] == 0) {
          throw PlatformException(code: 'PERMISSION_DENIED');
        }
        return {
          'ownPackage': 'com.eyye24.app',
          'homePackages': ['launcher'],
          'packages': ['a'],
          'classes': ['A'],
          'apps': {
            'a': {'label': 'App A', 'category': 'social'},
          },
          'events': Int64List.fromList([0, 0, 1, 1000, 0, 0, 2, 61000]),
        };
      });
      const api = MethodChannelAndroidUsageStatsApi();
      expect(await api.usageAccessStatus(), ScreenTimeAccess.granted);
      expect(
        api.queryUsageEvents(
          DateTime.fromMillisecondsSinceEpoch(0),
          DateTime.fromMillisecondsSinceEpoch(1),
        ),
        throwsA(isA<ScreenTimeAccessDeniedException>()),
      );
      final raw = await api.queryUsageEvents(
        DateTime.fromMillisecondsSinceEpoch(1),
        DateTime.fromMillisecondsSinceEpoch(2),
      );
      expect(raw.packages, ['a']);
      expect(raw.homePackages, {'launcher'});
      expect(raw.labels, {'a': 'App A'});
      expect(raw.categories, {'a': 'social'});
      expect(raw.events, [0, 0, 1, 1000, 0, 0, 2, 61000]);
    });

    test('iOS status strings', () {
      expect(ScreenTimeAccess.fromNative('approved'), ScreenTimeAccess.granted);
      expect(
        ScreenTimeAccess.fromNative('notDetermined'),
        ScreenTimeAccess.notDetermined,
      );
      expect(ScreenTimeAccess.fromNative('denied'), ScreenTimeAccess.denied);
      // iOS < 16.
      expect(
        ScreenTimeAccess.fromNative('unsupported'),
        ScreenTimeAccess.unavailable,
      );
    });
  });
}
