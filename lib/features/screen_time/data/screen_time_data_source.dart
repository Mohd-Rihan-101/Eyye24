import '../domain/screen_time.dart';
import 'screen_time_native_api.dart';
import 'usage_event_aggregator.dart';

/// Reads a Screen Time report. Implemented per source; the dashboard never
/// knows which one it got.
abstract interface class ScreenTimeDataSource {
  /// Today's apps plus the last 7 days ending today ([now]).
  Future<ScreenTimeReport> loadReport(DateTime now);
}

/// Real Android usage from UsageStatsManager (via [AndroidUsageStatsApi]).
///
/// EYYE24's own time, the home-screen launcher and system UI are excluded.
/// Throws [ScreenTimeAccessDeniedException] when Usage Access is off.
class AndroidScreenTimeDataSource implements ScreenTimeDataSource {
  const AndroidScreenTimeDataSource(this._api);

  final AndroidUsageStatsApi _api;

  static const days = 7;
  static const _systemPackages = {'android', 'com.android.systemui'};

  @override
  Future<ScreenTimeReport> loadReport(DateTime now) async {
    final today = DateTime(now.year, now.month, now.day);
    final dayStarts = [
      for (var i = days - 1; i >= 0; i--)
        DateTime(today.year, today.month, today.day - i),
    ];
    // One extra day of look-back: catches sessions already open at the
    // window's first midnight, and tells whether history covers that day.
    final queryStart = DateTime(today.year, today.month, today.day - days);
    final raw = await _api.queryUsageEvents(queryStart, now);
    final perDay = UsageEventAggregator.aggregate(
      events: raw.events,
      dayStarts: dayStarts,
      now: now,
    );
    final excluded = {raw.ownPackage, ...raw.homePackages, ..._systemPackages};

    // Android keeps events for only a few days ("Events are only kept by the
    // system for a few days" — UsageStatsManager.queryEvents). A day that
    // starts before the oldest retained event is complete; one containing
    // it is partial; one ending before it is unknown — never shown as 0.
    DayCoverage coverageOf(int i) {
      final first = raw.historyStartMs;
      if (first == null) return DayCoverage.none;
      final start = dayStarts[i].millisecondsSinceEpoch;
      final end = i + 1 < dayStarts.length
          ? dayStarts[i + 1].millisecondsSinceEpoch
          : now.millisecondsSinceEpoch;
      if (first <= start) return DayCoverage.complete;
      if (first < end) return DayCoverage.partial;
      return DayCoverage.none;
    }

    final week = <DailyScreenTime>[];
    for (var i = 0; i < dayStarts.length; i++) {
      final apps = <AppUsage>[];
      for (final MapEntry(key: index, value: ms) in perDay[i].entries) {
        if (index < 0 || index >= raw.packages.length) continue;
        final pkg = raw.packages[index];
        if (excluded.contains(pkg)) continue;
        apps.add(
          AppUsage(
            id: pkg,
            name: raw.labels[pkg] ?? pkg,
            category: AppUsageCategory.fromName(raw.categories[pkg]),
            usage: Duration(milliseconds: ms),
          ),
        );
      }
      apps.sort((a, b) => b.usage.compareTo(a.usage));
      week.add(
        DailyScreenTime(
          weekday: dayStarts[i].weekday,
          date: dayStarts[i],
          isToday: i == dayStarts.length - 1,
          usage: apps.fold(Duration.zero, (sum, a) => sum + a.usage),
          apps: apps,
          coverage: coverageOf(i),
        ),
      );
    }
    return ScreenTimeReport(
      todayApps: AppUsage.topWithOthers(week.last.apps),
      week: WeeklyScreenTime(week),
      generatedAt: now,
    );
  }
}

/// SAMPLE Screen Time data — only for demo builds on platforms with no
/// native source (desktop/web/tests). Always flagged [ScreenTimeReport.isSample]
/// and labelled DEMO DATA on screen; never used on Android or iOS.
class DemoScreenTimeDataSource implements ScreenTimeDataSource {
  const DemoScreenTimeDataSource();

  static const List<AppUsage> todayApps = [
    AppUsage(
      id: 'demo.youtube',
      name: 'YouTube',
      category: AppUsageCategory.video,
      usage: Duration(hours: 1, minutes: 12),
    ),
    AppUsage(
      id: 'demo.instagram',
      name: 'Instagram',
      category: AppUsageCategory.social,
      usage: Duration(minutes: 48),
    ),
    AppUsage(
      id: 'demo.chrome',
      name: 'Chrome',
      category: AppUsageCategory.browser,
      usage: Duration(minutes: 36),
    ),
    AppUsage(
      id: 'demo.games',
      name: 'Games',
      category: AppUsageCategory.games,
      usage: Duration(minutes: 29),
    ),
    AppUsage(
      id: 'demo.other',
      name: 'Other Apps',
      category: AppUsageCategory.other,
      usage: Duration(minutes: 20),
    ),
  ];

  static const List<DailyScreenTime> week = [
    DailyScreenTime(
      weekday: DateTime.monday,
      usage: Duration(hours: 2, minutes: 30),
    ),
    DailyScreenTime(
      weekday: DateTime.tuesday,
      usage: Duration(hours: 3, minutes: 15),
    ),
    DailyScreenTime(
      weekday: DateTime.wednesday,
      usage: Duration(hours: 4, minutes: 5),
    ),
    DailyScreenTime(
      weekday: DateTime.thursday,
      usage: Duration(hours: 2, minutes: 50),
    ),
    DailyScreenTime(
      weekday: DateTime.friday,
      usage: Duration(hours: 3, minutes: 40),
    ),
    DailyScreenTime(
      weekday: DateTime.saturday,
      usage: Duration(hours: 4, minutes: 20),
    ),
    DailyScreenTime(
      weekday: DateTime.sunday,
      usage: Duration(hours: 3, minutes: 25),
      isToday: true,
    ),
  ];

  @override
  Future<ScreenTimeReport> loadReport(DateTime now) async => ScreenTimeReport(
    todayApps: todayApps,
    week: WeeklyScreenTime(week),
    generatedAt: now,
    isSample: true,
  );
}
