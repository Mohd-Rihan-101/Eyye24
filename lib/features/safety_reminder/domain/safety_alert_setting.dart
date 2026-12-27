/// The user's switches for loud safety alerts, stored on the server
/// (`SafetyAlertSettings` in eyye24-Backend). Shown in this order.
enum SafetyAlertSetting {
  /// Ring this user's own phones when they are about to miss a check-in.
  ringMyPhone('safety_checkin_ring'),

  /// A loud alert when another circle member misses a check-in. When off,
  /// the alert still arrives at normal volume.
  loudMissedCheckIn('safety_missed_loud'),

  /// Allow both during quiet hours (10 PM to 7 AM, India time).
  atNight('safety_alerts_at_night');

  const SafetyAlertSetting(this.wireValue);

  /// The exact key the backend uses.
  final String wireValue;
}
