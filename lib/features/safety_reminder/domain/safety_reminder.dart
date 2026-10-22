/// How often the user is reminded to check in.
enum ReminderInterval {
  sixHours(6),
  twelveHours(12),
  twentyFourHours(24);

  const ReminderInterval(this.hours);
  final int hours;

  String get label => 'Every $hours hours';

  Duration get duration => Duration(hours: hours);
}

/// The user's Safety Reminder settings and check-in times.
///
/// [isConfigured] is false until the user saves a reminder for the first
/// time, which is what Home uses to show "Set your first reminder".
class SafetyReminder {
  const SafetyReminder({
    this.isConfigured = false,
    this.enabled = false,
    this.interval = ReminderInterval.twelveHours,
    this.nextCheckInAt,
    this.lastCheckInAt,
  });

  final bool isConfigured;
  final bool enabled;
  final ReminderInterval interval;
  final DateTime? nextCheckInAt;
  final DateTime? lastCheckInAt;

  bool get isActive => isConfigured && enabled;
}

/// "Today, 6:30 PM" / "Tomorrow, 6:30 AM" style label for a check-in time.
String formatCheckInTime(DateTime time, {DateTime? now}) {
  now ??= DateTime.now();
  final days = DateTime(
    time.year,
    time.month,
    time.day,
  ).difference(DateTime(now.year, now.month, now.day)).inDays;
  final day = switch (days) {
    0 => 'Today',
    1 => 'Tomorrow',
    -1 => 'Yesterday',
    _ => '${time.day}/${time.month}/${time.year}',
  };
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final minute = time.minute.toString().padLeft(2, '0');
  return '$day, $hour:$minute ${time.hour < 12 ? 'AM' : 'PM'}';
}
