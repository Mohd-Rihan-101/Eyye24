const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Readable local date and time for a device's `last_seen_at`:
/// "Today, 3:25 PM", "Yesterday, 9:40 PM", then "20 Oct, 3:25 PM" (with the
/// year once it differs from [now]'s).
String formatLastSeen(DateTime time, {DateTime? now}) {
  final local = time.toLocal();
  final current = (now ?? DateTime.now()).toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final clock = '$hour:$minute ${local.hour < 12 ? 'AM' : 'PM'}';

  bool sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
  if (sameDay(local, current)) return 'Today, $clock';
  final yesterday = DateTime(current.year, current.month, current.day - 1);
  if (sameDay(local, yesterday)) return 'Yesterday, $clock';
  final date = '${local.day} ${_months[local.month - 1]}';
  return local.year == current.year
      ? '$date, $clock'
      : '$date ${local.year}, $clock';
}
