import '../../../lost_phone/presentation/utils/last_seen_time.dart';

/// "just now", "4 min ago", then the absolute [formatLastSeen] form
/// ("Today, 3:25 PM") for anything an hour old or more.
String formatUpdatedAgo(DateTime time, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final elapsed = current.difference(time);
  if (elapsed.inSeconds < 60) return 'just now';
  if (elapsed.inMinutes < 60) return '${elapsed.inMinutes} min ago';
  return formatLastSeen(time, now: current);
}

/// "±12 m", or "±1.8 km" for approximate-location fixes.
String formatAccuracy(double meters) => meters >= 1000
    ? '±${(meters / 1000).toStringAsFixed(1)} km'
    : '±${meters.round()} m';
