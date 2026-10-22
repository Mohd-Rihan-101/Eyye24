const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Short relative timestamp for a notification: "Just now", "5 min ago",
/// "3 hr ago", "Yesterday", then a date ("12 Oct", with the year once it
/// differs from [now]'s).
String formatNotificationTime(DateTime time, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final elapsed = current.difference(time);
  if (elapsed.inMinutes < 1) return 'Just now';
  if (elapsed.inMinutes < 60) return '${elapsed.inMinutes} min ago';
  if (elapsed.inHours < 24) return '${elapsed.inHours} hr ago';
  if (elapsed.inHours < 48) return 'Yesterday';
  final date = '${time.day} ${_months[time.month - 1]}';
  return time.year == current.year ? date : '$date ${time.year}';
}
