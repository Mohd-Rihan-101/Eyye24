import 'screen_time_native_api.dart';

/// Turns Android foreground events into per-day, per-package foreground time.
///
/// An app is "in the foreground" from the moment its first activity resumes
/// until its last resumed activity pauses, or the screen turns off / the
/// device shuts down. Sessions crossing midnight are split between days.
/// A session still open at [now] is counted up to [now]. A session whose
/// start predates [rangeStart] (pause with no resume in range) is ignored.
abstract final class UsageEventAggregator {
  /// One map per day (oldest first) of package index -> milliseconds.
  /// [dayStarts] are local midnights, ascending; the last day ends at [now].
  static List<Map<int, int>> aggregate({
    required List<int> events,
    required List<DateTime> dayStarts,
    required DateTime now,
  }) {
    assert(events.length % 4 == 0);
    final starts = [for (final d in dayStarts) d.millisecondsSinceEpoch];
    final rangeStart = starts.first;
    final nowMs = now.millisecondsSinceEpoch;
    final perDay = [for (final _ in starts) <int, int>{}];

    void add(int pkg, int from, int to) {
      final s = from < rangeStart ? rangeStart : from;
      final e = to > nowMs ? nowMs : to;
      if (e <= s) return;
      for (var i = 0; i < starts.length; i++) {
        final dayStart = starts[i];
        final dayEnd = i + 1 < starts.length ? starts[i + 1] : nowMs;
        final overlap =
            (e < dayEnd ? e : dayEnd) - (s > dayStart ? s : dayStart);
        if (overlap > 0) {
          perDay[i][pkg] = (perDay[i][pkg] ?? 0) + overlap;
        }
      }
    }

    final resumed = <int, Set<int>>{};
    final sessionStart = <int, int>{};

    void closeAll(int at) {
      for (final pkg in sessionStart.keys) {
        add(pkg, sessionStart[pkg]!, at);
      }
      sessionStart.clear();
      resumed.clear();
    }

    for (var i = 0; i < events.length; i += 4) {
      final pkg = events[i];
      final cls = events[i + 1];
      final type = events[i + 2];
      final time = events[i + 3];
      switch (type) {
        case UsageEventType.resumed:
          final set = resumed.putIfAbsent(pkg, () => <int>{});
          if (set.isEmpty) sessionStart[pkg] = time;
          set.add(cls);
        case UsageEventType.paused:
          final set = resumed[pkg];
          if (set == null || !set.remove(cls)) continue;
          if (set.isEmpty) {
            add(pkg, sessionStart.remove(pkg)!, time);
            resumed.remove(pkg);
          }
        case UsageEventType.screenOff:
          closeAll(time);
      }
    }
    closeAll(nowMs);
    return perDay;
  }
}
