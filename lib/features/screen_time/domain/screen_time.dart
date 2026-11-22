/// Screen Time domain models.
///
/// Source-agnostic: filled from Android usage statistics
/// (`AndroidScreenTimeDataSource`) or, on platforms without a native source
/// in demo builds only, from labelled SAMPLE values
/// (`DemoScreenTimeDataSource`). iOS does not use these models for usage —
/// Apple keeps iPhone reports inside its own protected report view.
library;

/// Broad kind of app, used only to pick an icon and accent color.
enum AppUsageCategory {
  video,
  social,
  browser,
  games,
  other;

  static AppUsageCategory fromName(String? name) =>
      values.where((c) => c.name == name).firstOrNull ?? other;
}

/// Time spent in one app (or a group of apps) during one day.
class AppUsage {
  const AppUsage({
    required this.id,
    required this.name,
    required this.category,
    required this.usage,
  });

  /// Android package name, or a fixed id for grouped/sample rows.
  final String id;
  final String name;
  final AppUsageCategory category;
  final Duration usage;

  /// Id of the row that groups the smallest apps.
  static const otherAppsId = 'other_apps';

  /// This app's share of [total], from 0 to 1.
  double shareOf(Duration total) =>
      total.inSeconds <= 0 ? 0 : usage.inSeconds / total.inSeconds;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'category': category.name,
    'usage_ms': usage.inMilliseconds,
  };

  static AppUsage fromJson(Map<String, dynamic> json) => AppUsage(
    id: json['id'] as String,
    name: json['name'] as String,
    category: AppUsageCategory.fromName(json['category'] as String?),
    usage: Duration(milliseconds: (json['usage_ms'] as num).toInt()),
  );

  /// The [maxRows] most-used apps of at least a minute, most used first,
  /// with everything else summed into one "Other apps" row. The total is
  /// unchanged.
  static List<AppUsage> topWithOthers(List<AppUsage> apps, {int maxRows = 6}) {
    final sorted = [...apps]..sort((a, b) => b.usage.compareTo(a.usage));
    final shown = <AppUsage>[];
    var rest = Duration.zero;
    var restCount = 0;
    for (final app in sorted) {
      if (app.usage <= Duration.zero) continue;
      if (shown.length < maxRows && app.usage >= const Duration(minutes: 1)) {
        shown.add(app);
      } else {
        rest += app.usage;
        restCount++;
      }
    }
    if (restCount > 0) {
      shown.add(
        AppUsage(
          id: otherAppsId,
          name: 'Other apps',
          category: AppUsageCategory.other,
          usage: rest,
        ),
      );
    }
    return shown;
  }
}

/// Total screen time on one day.
/// How much of a day the platform still had history for.
///
/// Android keeps usage events for only a few days, so the oldest days of a
/// 7-day window may be partly or wholly unknown. Unknown is never shown as
/// zero usage.
enum DayCoverage {
  /// History covers the whole day.
  complete,

  /// History starts part-way through the day; usage may be under-counted.
  partial,

  /// No history for this day — usage is unknown, not zero.
  none;

  static DayCoverage fromName(String? name) =>
      values.where((c) => c.name == name).firstOrNull ?? complete;
}

class DailyScreenTime {
  const DailyScreenTime({
    required this.weekday,
    required this.usage,
    this.isToday = false,
    this.date,
    this.apps = const [],
    this.coverage = DayCoverage.complete,
  });

  /// [DateTime.monday] (1) … [DateTime.sunday] (7).
  final int weekday;
  final Duration usage;
  final bool isToday;

  /// Local calendar day; null for the fixed sample week.
  final DateTime? date;

  /// Every app used that day (real data only; empty for sample data).
  final List<AppUsage> apps;

  final DayCoverage coverage;

  bool get hasData => coverage != DayCoverage.none;

  DailyScreenTime copyWith({bool? isToday}) => DailyScreenTime(
    weekday: weekday,
    usage: usage,
    isToday: isToday ?? this.isToday,
    date: date,
    apps: apps,
    coverage: coverage,
  );

  static const _short = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _long = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  String get shortLabel => _short[weekday - 1];
  String get dayName => _long[weekday - 1];

  Map<String, dynamic> toJson() => {
    'weekday': weekday,
    'usage_ms': usage.inMilliseconds,
    'is_today': isToday,
    if (date != null) 'date': _isoDate(date!),
    'apps': [for (final app in apps) app.toJson()],
    'coverage': coverage.name,
  };

  static DailyScreenTime fromJson(Map<String, dynamic> json) => DailyScreenTime(
    weekday: (json['weekday'] as num).toInt(),
    usage: Duration(milliseconds: (json['usage_ms'] as num).toInt()),
    isToday: json['is_today'] == true,
    date: json['date'] is String
        ? DateTime.parse(json['date'] as String)
        : null,
    apps: [
      for (final app in (json['apps'] as List? ?? const []))
        AppUsage.fromJson((app as Map).cast<String, dynamic>()),
    ],
    coverage: DayCoverage.fromName(json['coverage'] as String?),
  );
}

String _isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Seven days of screen time with the derived weekly statistics.
class WeeklyScreenTime {
  WeeklyScreenTime(List<DailyScreenTime> days)
    : assert(days.isNotEmpty),
      days = List.unmodifiable(days);

  /// Oldest first; the last day is today for real data.
  final List<DailyScreenTime> days;

  /// Days the platform had history for. Statistics use only these, so an
  /// unknown day never drags the average down or becomes "lowest".
  List<DailyScreenTime> get daysWithData =>
      days.where((d) => d.hasData).toList();

  bool get isComplete => days.every((d) => d.coverage == DayCoverage.complete);

  Duration get total => days.fold(Duration.zero, (sum, d) => sum + d.usage);

  /// Mean per day with data, rounded to the nearest minute.
  Duration get dailyAverage {
    final known = daysWithData;
    if (known.isEmpty) return Duration.zero;
    final sum = known.fold(Duration.zero, (s, d) => s + d.usage);
    return Duration(minutes: (sum.inSeconds / 60 / known.length).round());
  }

  /// The first day with data and the most usage; null if no day has data.
  DailyScreenTime? get highest => daysWithData.isEmpty
      ? null
      : daysWithData.reduce((a, b) => b.usage > a.usage ? b : a);

  /// The first day with data and the least usage; null if no day has data.
  DailyScreenTime? get lowest => daysWithData.isEmpty
      ? null
      : daysWithData.reduce((a, b) => b.usage < a.usage ? b : a);

  int daysOverLimit(Duration limit) =>
      daysWithData.where((d) => d.usage > limit).length;
}

/// Everything the dashboard shows: today's apps and the 7-day report.
class ScreenTimeReport {
  const ScreenTimeReport({
    required this.todayApps,
    required this.week,
    required this.generatedAt,
    this.isSample = false,
  });

  /// Today's apps as displayed (top apps plus "Other apps").
  final List<AppUsage> todayApps;
  final WeeklyScreenTime week;

  /// When the data was read from the device.
  final DateTime generatedAt;

  /// True only for labelled demo data — never for device data.
  final bool isSample;

  Duration get todayTotal =>
      todayApps.fold(Duration.zero, (sum, a) => sum + a.usage);

  bool get hasAnyUsage => week.total > Duration.zero;

  /// Fills past days the fresh read could not fully cover (Android forgot
  /// the events) from a previously saved read of the same calendar day that
  /// covered it better. Today is always the fresh value.
  ScreenTimeReport mergedWith(ScreenTimeReport? saved) {
    if (saved == null || isSample) return this;
    final savedByDate = {
      for (final d in saved.week.days)
        if (d.date != null) _isoDate(d.date!): d,
    };
    final days = [
      for (final (i, day) in week.days.indexed)
        if (i == week.days.length - 1 || day.date == null)
          day
        else
          switch (savedByDate[_isoDate(day.date!)]) {
            final s? when s.coverage.index < day.coverage.index => s.copyWith(
              isToday: false,
            ),
            _ => day,
          },
    ];
    return ScreenTimeReport(
      todayApps: todayApps,
      week: WeeklyScreenTime(days),
      generatedAt: generatedAt,
    );
  }

  /// This report seen on [now]'s date: "today" is re-derived, so a saved
  /// report from an earlier day never labels an old day as today.
  ScreenTimeReport asOf(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return ScreenTimeReport(
      todayApps: todayApps,
      generatedAt: generatedAt,
      isSample: isSample,
      week: WeeklyScreenTime([
        for (final d in week.days)
          d.date == null ? d : d.copyWith(isToday: d.date == today),
      ]),
    );
  }

  /// Whether [todayApps] are from [now]'s calendar day.
  bool isFromDay(DateTime now) =>
      generatedAt.year == now.year &&
      generatedAt.month == now.month &&
      generatedAt.day == now.day;

  Map<String, dynamic> toJson() => {
    'generated_at': generatedAt.toUtc().toIso8601String(),
    'today_apps': [for (final app in todayApps) app.toJson()],
    'days': [for (final day in week.days) day.toJson()],
  };

  static ScreenTimeReport fromJson(Map<String, dynamic> json) =>
      ScreenTimeReport(
        generatedAt: DateTime.parse(json['generated_at'] as String).toLocal(),
        todayApps: [
          for (final app in json['today_apps'] as List)
            AppUsage.fromJson((app as Map).cast<String, dynamic>()),
        ],
        week: WeeklyScreenTime([
          for (final day in json['days'] as List)
            DailyScreenTime.fromJson((day as Map).cast<String, dynamic>()),
        ]),
      );
}

/// Today's total measured against the daily limit.
class ScreenTimeSummary {
  const ScreenTimeSummary({required this.totalUsage, required this.dailyLimit});

  /// Sums [apps] — the summary always matches the app-wise list.
  factory ScreenTimeSummary.fromApps(
    List<AppUsage> apps, {
    required Duration dailyLimit,
  }) => ScreenTimeSummary(
    totalUsage: apps.fold(Duration.zero, (sum, a) => sum + a.usage),
    dailyLimit: dailyLimit,
  );

  final Duration totalUsage;
  final Duration dailyLimit;

  bool get isOverLimit => totalUsage > dailyLimit;

  /// Time left before the limit; zero once it is reached.
  Duration get remaining =>
      isOverLimit ? Duration.zero : dailyLimit - totalUsage;

  /// How far past the limit; zero while within it.
  Duration get overBy => isOverLimit ? totalUsage - dailyLimit : Duration.zero;

  /// Used fraction of the limit, clamped to 0…1 for progress indicators.
  double get progress => dailyLimit.inSeconds <= 0
      ? 1
      : (totalUsage.inSeconds / dailyLimit.inSeconds).clamp(0.0, 1.0);

  /// Used percentage of the limit, unclamped (e.g. 171 when well over).
  int get percentUsed => dailyLimit.inSeconds <= 0
      ? 100
      : (totalUsage.inSeconds * 100 / dailyLimit.inSeconds).round();
}

/// The user's Screen Time preferences.
///
/// The daily limit is informational: EYYE24 compares usage against it and
/// (on iPhone, when set up) can alert at the threshold. Nothing is blocked.
class ScreenTimeSettings {
  const ScreenTimeSettings({this.dailyLimit = defaultDailyLimit});

  static const Duration defaultDailyLimit = Duration(hours: 4);

  /// The limits the user can pick from.
  static const List<Duration> limitOptions = [
    Duration(hours: 2),
    Duration(hours: 3),
    Duration(hours: 4),
    Duration(hours: 5),
    Duration(hours: 6),
  ];

  final Duration dailyLimit;
}
