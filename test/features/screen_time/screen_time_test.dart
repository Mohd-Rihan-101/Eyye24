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
import 'package:eyye24_app/features/screen_time/presentation/utils/screen_time_format.dart';
import 'package:eyye24_app/features/screen_time/presentation/widgets/screen_time_state_cards.dart';

import '../../support/demo_test_doubles.dart';
import 'screen_time_test_doubles.dart';

Widget _app({
  ScreenTimePlatform platform = ScreenTimePlatform.unsupported,
  FakeLocalStore? store,
  FakeAndroidUsageStatsApi? android,
  FakeIosFamilyControlsApi? ios,
  bool demoMode = true,
}) => ProviderScope(
  overrides: [
    ...screenTimeOverrides(
      platform: platform,
      store: store,
      android: android,
      ios: ios,
      demoMode: demoMode,
    ),
    // No real UiKitView in tests.
    iosScreenTimeReportViewBuilderProvider.overrideWithValue(
      (period) => Center(child: Text('APPLE REPORT $period')),
    ),
  ],
  child: MaterialApp(theme: AppTheme.light, home: const ScreenTimeScreen()),
);

Text _textOf(WidgetTester tester, Key key) => tester.widget<Text>(
  find
      .descendant(
        of: find.byKey(key),
        matching: find.byType(Text),
        matchRoot: true,
      )
      .first,
);

/// The dashboard is a lazy ListView: scroll [finder] into view (down, or up
/// when [up]) so it is built.
Future<void> _scrollTo(
  WidgetTester tester,
  Finder finder, {
  bool up = false,
}) async {
  await tester.scrollUntilVisible(
    finder,
    up ? -150 : 150,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

Future<void> _pickLimit(WidgetTester tester, int hours) async {
  await _scrollTo(tester, find.text('Change'));
  await tester.tap(find.text('Change'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('limit-option-$hours')));
  await tester.pumpAndSettle();
}

FakeLocalStore _consented() => FakeLocalStore()
  ..values[consentKey] = jsonEncode({
    'granted_at': DateTime(2026, 11, 20).toUtc().toIso8601String(),
  });

RawUsageEvents _realEvents() {
  final b = EventsBuilder()
    ..session(0, at(0, 9), at(0, 10, 5)) // WhatsApp 65m
    ..session(1, at(0, 11), at(0, 11, 20)) // Maps 20m
    ..session(0, at(1, 20), at(1, 21)); // WhatsApp 60m yesterday
  return RawUsageEvents(
    ownPackage: 'com.eyye24.app',
    homePackages: const {},
    packages: const ['com.whatsapp', 'com.google.android.apps.maps'],
    labels: const {
      'com.whatsapp': 'WhatsApp',
      'com.google.android.apps.maps': 'Maps',
    },
    categories: const {'com.whatsapp': 'social'},
    events: b.events,
  );
}

Future<void> _resume(WidgetTester tester) async {
  // Leave for system Settings and come back, one legal step at a time.
  for (final s in const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
  await tester.pumpAndSettle();
}

void main() {
  group('sample data (demo build, platform without a native source)', () {
    test('demo values and calculations', () {
      const apps = DemoScreenTimeDataSource.todayApps;
      final week = WeeklyScreenTime(DemoScreenTimeDataSource.week);
      final summary = ScreenTimeSummary.fromApps(
        apps,
        dailyLimit: ScreenTimeSettings.defaultDailyLimit,
      );
      expect(summary.totalUsage, const Duration(hours: 3, minutes: 25));
      expect(summary.remaining, const Duration(minutes: 35));
      expect(summary.percentUsed, 85);
      ScreenTimeSummary withLimit(int h) =>
          ScreenTimeSummary.fromApps(apps, dailyLimit: Duration(hours: h));
      expect(withLimit(3).remaining, Duration.zero);
      expect(withLimit(3).overBy, const Duration(minutes: 25));
      expect(withLimit(3).progress, 1.0);
      expect(withLimit(2).percentUsed, 171);
      expect(week.dailyAverage, const Duration(hours: 3, minutes: 26));
      expect(week.highest!.dayName, 'Saturday');
      expect(week.lowest!.dayName, 'Monday');
      expect(week.daysOverLimit(const Duration(hours: 4)), 2);
    });

    test('duration formatting', () {
      expect(formatUsageShort(const Duration(hours: 3, minutes: 25)), '3h 25m');
      expect(formatUsageShort(const Duration(minutes: 48)), '48m');
      expect(formatUsageShort(Duration.zero), '0m');
      expect(
        formatUsageLong(const Duration(hours: 1, minutes: 1)),
        '1 hour 1 minute',
      );
      expect(formatClock(DateTime(2026, 1, 1, 9, 5)), '09:05');
    });

    test('saved settings only accept offered limits', () {
      final controller = ScreenTimeSettingsController();
      expect(
        controller.fromJson({'daily_limit_minutes': 180}).dailyLimit,
        const Duration(hours: 3),
      );
      for (final bad in <Object?>[7, '180', null, 999]) {
        expect(
          controller.fromJson({'daily_limit_minutes': bad}).dailyLimit,
          ScreenTimeSettings.defaultDailyLimit,
        );
      }
    });

    test('report snapshot JSON round-trips', () async {
      final report = await const DemoScreenTimeDataSource().loadReport(testNow);
      final back = ScreenTimeReport.fromJson(
        jsonDecode(jsonEncode(report.toJson())) as Map<String, dynamic>,
      );
      expect(back.todayTotal, report.todayTotal);
      expect(back.week.total, report.week.total);
      expect(back.generatedAt, testNow);
    });

    testWidgets('renders the dashboard clearly labelled DEMO DATA', (
      tester,
    ) async {
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();

      expect(find.text('Screen Time'), findsOneWidget);
      expect(find.text('Monitor daily device usage.'), findsOneWidget);
      expect(find.text('DEMO DATA'), findsOneWidget);
      expect(find.text('Sample device'), findsOneWidget);
      expect(
        find.textContaining("not your phone's real activity"),
        findsOneWidget,
      );
      expect(find.text('of 4h limit'), findsOneWidget);
      expect(find.text('85% of daily limit used'), findsOneWidget);
      expect(
        _textOf(tester, const ValueKey('screen-time-remaining')).data,
        '35m',
      );
      await _scrollTo(tester, find.text('Total 3h 25m'));
      expect(find.text('YouTube'), findsOneWidget);
      expect(find.text('35%'), findsOneWidget);
      // No consent/withdraw UI for sample data.
      expect(find.text('Stop using Screen Time'), findsNothing);
    });

    testWidgets('This Week shows the sample week; bars are selectable', (
      tester,
    ) async {
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();

      await tester.tap(find.text('This Week'));
      await tester.pumpAndSettle();
      expect(find.text('Sample week'), findsOneWidget);

      await _scrollTo(tester, find.byKey(const ValueKey('weekly-bar-6')));
      expect(
        _textOf(tester, const ValueKey('weekly-selected-day')).data,
        'Sunday (today)',
      );
      await tester.tap(find.byKey(const ValueKey('weekly-bar-6')));
      await tester.pumpAndSettle();
      expect(
        _textOf(tester, const ValueKey('weekly-selected-usage')).data,
        '4h 20m',
      );
      await _scrollTo(tester, find.byKey(const ValueKey('weekly-over-limit')));
      expect(
        find.textContaining('2 of 7 days over your 4h limit'),
        findsOneWidget,
      );
    });

    testWidgets('changing the limit updates remaining time, confirms and is '
        'saved', (tester) async {
      final store = FakeLocalStore();
      await tester.pumpWidget(_app(store: store));
      await tester.pumpAndSettle();

      await _scrollTo(tester, find.text('Change'));
      expect(find.text('DEMO SETTING'), findsOneWidget);
      await _pickLimit(tester, 5);

      expect(find.text('5 hours a day'), findsOneWidget);
      expect(
        find.text('Daily limit set to 5 hours (demo — no apps are blocked).'),
        findsOneWidget,
      );
      expect(jsonDecode(store.values[settingsKey]!), {
        'daily_limit_minutes': 300,
      });
      await _scrollTo(
        tester,
        find.byKey(const ValueKey('screen-time-status')),
        up: true,
      );
      expect(
        _textOf(tester, const ValueKey('screen-time-remaining')).data,
        '1h 35m',
      );

      await _pickLimit(tester, 3);
      await _scrollTo(tester, find.text('Over limit by 25m'), up: true);
      expect(
        _textOf(tester, const ValueKey('screen-time-remaining')).data,
        '0m',
      );
    });

    testWidgets('non-demo build: no sample numbers', (tester) async {
      await tester.pumpWidget(_app(demoMode: false));
      await tester.pumpAndSettle();
      expect(find.text('Screen Time unavailable'), findsOneWidget);
      expect(find.textContaining('Android phones and iPhones'), findsOneWidget);
      expect(find.text('DEMO DATA'), findsNothing);
      expect(find.text('YouTube'), findsNothing);
    });
  });

  group('Android', () {
    testWidgets('consent → Usage Access → real report after returning from '
        'Settings', (tester) async {
      final api = FakeAndroidUsageStatsApi()..events = _realEvents();
      await tester.pumpWidget(
        _app(platform: ScreenTimePlatform.android, android: api),
      );
      await tester.pumpAndSettle();

      // Consent explains purpose and what is never collected.
      expect(find.text('Turn on Screen Time'), findsOneWidget);
      expect(find.textContaining('Never collected'), findsOneWidget);
      expect(find.textContaining('Nothing is uploaded'), findsOneWidget);
      expect(find.text('DEMO DATA'), findsNothing);
      await _scrollTo(tester, find.text('I agree — continue'));
      await tester.tap(find.text('I agree — continue'));
      await tester.pumpAndSettle();

      expect(find.text('Allow Usage Access'), findsOneWidget);
      await tester.tap(find.text('Open Usage Access settings'));
      await tester.pumpAndSettle();
      expect(api.settingsOpened, 1);

      api.access = ScreenTimeAccess.granted;
      await _resume(tester);

      expect(find.text('This phone'), findsOneWidget);
      expect(find.textContaining('Measured by Android'), findsOneWidget);
      expect(find.text('DEMO DATA'), findsNothing);
      expect(find.text('1h 25m'), findsWidgets); // 65m + 20m today
      expect(find.byKey(const ValueKey('screen-time-updated')), findsOneWidget);
      expect(find.textContaining('no Screen Time server yet'), findsOneWidget);
      await _scrollTo(tester, find.text('Maps'));
      expect(find.text('WhatsApp'), findsOneWidget);
      expect(find.text('Sample week'), findsNothing);

      await _scrollTo(tester, find.text('This Week'), up: true);
      await tester.tap(find.text('This Week'));
      await tester.pumpAndSettle();
      expect(find.text('Last 7 days'), findsOneWidget);
    });

    testWidgets('revoked Usage Access is detected on resume', (tester) async {
      final api = FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted)
        ..events = _realEvents();
      await tester.pumpWidget(
        _app(
          platform: ScreenTimePlatform.android,
          android: api,
          store: _consented(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Measured by Android'), findsOneWidget);

      api.access = ScreenTimeAccess.denied;
      await _resume(tester);

      expect(find.text('Allow Usage Access'), findsOneWidget);
      expect(find.text('WhatsApp'), findsNothing);
    });

    testWidgets('no recorded use shows the "not yet collected" state', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          platform: ScreenTimePlatform.android,
          android: FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted),
          store: _consented(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No usage recorded yet'), findsOneWidget);
    });

    testWidgets('stale snapshot is labelled with its time', (tester) async {
      final store = _consented();
      final api = FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted)
        ..events = _realEvents();
      await tester.pumpWidget(
        _app(platform: ScreenTimePlatform.android, android: api, store: store),
      );
      await tester.pumpAndSettle();

      api.queryError = const ScreenTimeUnavailableException();
      await _resume(tester);

      expect(
        find.textContaining('Showing saved data from 22 Nov, 15:00'),
        findsOneWidget,
      );
    });

    testWidgets('withdrawing consent asks to confirm, then offers the system '
        'switch', (tester) async {
      final store = _consented();
      final api = FakeAndroidUsageStatsApi(access: ScreenTimeAccess.granted)
        ..events = _realEvents();
      await tester.pumpWidget(
        _app(platform: ScreenTimePlatform.android, android: api, store: store),
      );
      await tester.pumpAndSettle();

      await _scrollTo(tester, find.text('Stop using Screen Time'));
      await tester.tap(find.text('Stop using Screen Time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Withdraw consent'));
      await tester.pumpAndSettle();

      expect(find.textContaining('consent withdrawn'), findsOneWidget);
      expect(find.text('Turn off Usage Access'), findsOneWidget);
      expect(store.values, isNot(contains(snapshotKey)));
      await tester.tap(find.text('Turn off Usage Access'));
      expect(api.settingsOpened, 1);
    });
  });

  group('iOS', () {
    testWidgets('consent → authorization → Apple report view; no Flutter '
        'usage figures', (tester) async {
      final ios = FakeIosFamilyControlsApi();
      await tester.pumpWidget(_app(platform: ScreenTimePlatform.ios, ios: ios));
      await tester.pumpAndSettle();

      expect(find.textContaining('cannot read, save or upload'), findsOne);
      await _scrollTo(tester, find.text('I agree — continue'));
      await tester.tap(find.text('I agree — continue'));
      await tester.pumpAndSettle();

      expect(find.text('Allow Screen Time access'), findsOneWidget);
      expect(
        find.textContaining('does not make someone part of your Apple family'),
        findsOneWidget,
      );
      await tester.tap(find.text('Use on my iPhone'));
      await tester.pumpAndSettle();
      expect(ios.calls, ['request:individual']);

      expect(find.text('This iPhone'), findsOneWidget);
      expect(find.text('APPLE REPORT day'), findsOneWidget);
      expect(find.text("Today's screen time"), findsNothing);
      expect(find.textContaining("doesn't let apps export"), findsOneWidget);

      await tester.tap(find.text('This Week'));
      await tester.pumpAndSettle();
      expect(find.text('APPLE REPORT week'), findsOneWidget);

      await _scrollTo(tester, find.text('Limit alerts'));
      expect(find.text('No apps or categories chosen yet.'), findsOneWidget);
    });

    testWidgets('build without Family Controls -> not set up', (tester) async {
      await tester.pumpWidget(
        _app(
          platform: ScreenTimePlatform.ios,
          store: _consented(),
          ios: FakeIosFamilyControlsApi()..notConfigured = true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text("Screen Time isn't set up in this build"), findsOne);
    });
  });

  for (final (name, platform, consented) in [
    ('consent', ScreenTimePlatform.android, false),
    ('access', ScreenTimePlatform.ios, true),
    ('dashboard', ScreenTimePlatform.unsupported, false),
  ]) {
    testWidgets('small screen does not overflow ($name)', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(platform: platform, store: consented ? _consented() : null),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
