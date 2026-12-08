const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "8 Dec 2026": the UTC CALENDAR date of a subscription start/expiry.
///
/// The backend sends these as dates at midnight UTC. Shown with a time
/// they read "5:30 AM" in India, and converted to local time they move to
/// the previous day west of UTC — so the date is taken in UTC and no time
/// is shown.
String formatSubscriptionDate(DateTime value) {
  final utc = value.toUtc();
  return '${utc.day} ${_months[utc.month - 1]} ${utc.year}';
}

/// "1 Dec 2026, 3:04 PM" in the device's local time.
String formatSubscriptionDateTime(DateTime value) {
  final local = value.toLocal();
  final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final period = local.hour < 12 ? 'AM' : 'PM';
  return '${local.day} ${_months[local.month - 1]} ${local.year}, '
      '$hour12:$minute $period';
}
