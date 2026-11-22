/// Compact duration label: `3h 25m`, `48m`, `4h`, `0m`.
String formatUsageShort(Duration duration) {
  final hours = duration.inHours;
  final minutes = duration.inMinutes % 60;
  if (hours == 0) return '${minutes}m';
  if (minutes == 0) return '${hours}h';
  return '${hours}h ${minutes}m';
}

/// Spelled-out duration: `3 hours 25 minutes`, `1 hour`, `48 minutes`.
String formatUsageLong(Duration duration) {
  final hours = duration.inHours;
  final minutes = duration.inMinutes % 60;
  String unit(int n, String word) => '$n $word${n == 1 ? '' : 's'}';
  if (hours == 0) return unit(minutes, 'minute');
  if (minutes == 0) return unit(hours, 'hour');
  return '${unit(hours, 'hour')} ${unit(minutes, 'minute')}';
}

String _two(int n) => n.toString().padLeft(2, '0');

/// `14:05`.
String formatClock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// `21 Nov, 14:05`.
String formatDateTime(DateTime t) =>
    '${t.day} ${_months[t.month - 1]}, ${formatClock(t)}';
