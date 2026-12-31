/// How often the user is reminded to check in (`interval_hours`: the server
/// accepts exactly 6, 12 or 24).
enum ReminderInterval {
  sixHours(6),
  twelveHours(12),
  twentyFourHours(24);

  const ReminderInterval(this.hours);
  final int hours;

  String get label => 'Every $hours hours';

  Duration get duration => Duration(hours: hours);

  static ReminderInterval? fromHours(Object? hours) {
    for (final interval in values) {
      if (interval.hours == hours) return interval;
    }
    return null;
  }
}

/// The server's `status`, computed by the backend at `server_time`:
///  * [off]: disabled or never set up;
///  * [ok]: before `next_due_at`;
///  * [due]: past `next_due_at`, within the grace period;
///  * [missed]: past the grace period (the Safe Circle is alerted).
enum SafetyReminderStatus {
  off('off'),
  ok('ok'),
  due('due'),
  missed('missed');

  const SafetyReminderStatus(this.wireValue);
  final String wireValue;

  static SafetyReminderStatus? fromWire(Object? value) {
    for (final status in values) {
      if (status.wireValue == value) return status;
    }
    return null;
  }
}

/// The signed-in user's Safety Reminder, as the server last reported it
/// (`GET/PUT /safety-reminder`, `POST /safety-reminder/check-in`).
///
/// Times are local [DateTime]s converted from the server's UTC values.
/// Nothing here is computed on the device except [statusAt], which moves
/// the server's own status forward with the server's clock.
class SafetyReminder {
  const SafetyReminder({
    required this.enabled,
    required this.interval,
    required this.status,
    this.configured,
    this.nextCheckInAt,
    this.lastCheckInAt,
    this.missedAlertSentAt,
    this.graceMinutes = 60,
    this.clockOffset = Duration.zero,
  });

  final bool enabled;
  final ReminderInterval interval;
  final SafetyReminderStatus status;

  /// `configured`: true when the user has a saved reminder (even one that is
  /// turned off), false when it was never set up. Null when the backend did
  /// not send the field (an older backend); [isConfigured] then falls back
  /// to guessing from the other fields.
  final bool? configured;

  /// `next_due_at`: when the next check-in is due. Null while off.
  final DateTime? nextCheckInAt;

  /// `last_check_in_at`.
  final DateTime? lastCheckInAt;

  /// `missed_alert_sent_at`: set only when the Safe Circle was alerted for
  /// the current cycle.
  final DateTime? missedAlertSentAt;

  /// `grace_minutes`: how long after [nextCheckInAt] the Safe Circle is
  /// alerted.
  final int graceMinutes;

  /// `server_time` minus the device clock when the response arrived. Add it
  /// to the device time to get the server's time.
  final Duration clockOffset;

  /// Whether the user ever saved a reminder: the server's [configured] flag.
  /// Without it (older backend) a reminder that is on, or has any history,
  /// counts as configured, and an "off" reminder without history reads as
  /// never set up.
  bool get isConfigured =>
      configured ??
      (enabled || lastCheckInAt != null || missedAlertSentAt != null);

  bool get isActive => enabled;

  /// The server's time now, from the device clock [deviceNow].
  DateTime serverNow(DateTime deviceNow) => deviceNow.add(clockOffset);

  /// [status] carried forward to [deviceNow] using the server's clock: an
  /// "ok" reminder becomes "due" once `next_due_at` passes, without waiting
  /// for the next request. Never moves backwards (only the server clears
  /// due / missed).
  SafetyReminderStatus statusAt(DateTime deviceNow) {
    final next = nextCheckInAt;
    if (!enabled || next == null) return status;
    final now = serverNow(deviceNow);
    final SafetyReminderStatus byClock;
    if (now.isBefore(next)) {
      byClock = SafetyReminderStatus.ok;
    } else if (now.isBefore(next.add(Duration(minutes: graceMinutes)))) {
      byClock = SafetyReminderStatus.due;
    } else {
      byClock = SafetyReminderStatus.missed;
    }
    return byClock.index > status.index ? byClock : status;
  }

  SafetyReminder copyWith({
    bool? enabled,
    ReminderInterval? interval,
    SafetyReminderStatus? status,
    bool? Function()? configured,
    DateTime? Function()? nextCheckInAt,
    DateTime? Function()? lastCheckInAt,
    DateTime? Function()? missedAlertSentAt,
  }) {
    return SafetyReminder(
      enabled: enabled ?? this.enabled,
      interval: interval ?? this.interval,
      status: status ?? this.status,
      configured: configured != null ? configured() : this.configured,
      nextCheckInAt: nextCheckInAt != null
          ? nextCheckInAt()
          : this.nextCheckInAt,
      lastCheckInAt: lastCheckInAt != null
          ? lastCheckInAt()
          : this.lastCheckInAt,
      missedAlertSentAt: missedAlertSentAt != null
          ? missedAlertSentAt()
          : this.missedAlertSentAt,
      graceMinutes: graceMinutes,
      clockOffset: clockOffset,
    );
  }

  /// Parses the documented `data` object. Throws [FormatException] for a
  /// missing or malformed field; nothing is filled in. [receivedAt] is the
  /// device time the response arrived, for [clockOffset].
  factory SafetyReminder.fromJson(
    Map<String, dynamic> json, {
    required DateTime receivedAt,
  }) {
    final enabled = json['enabled'];
    final interval = ReminderInterval.fromHours(json['interval_hours']);
    final status = SafetyReminderStatus.fromWire(json['status']);
    final grace = json['grace_minutes'];
    final serverTime = _requiredDate(json, 'server_time');
    final configured = json['configured'];
    if (enabled is! bool) throw const FormatException('enabled');
    // Optional (older backends do not send it), but a malformed value is an
    // error, not a guess.
    if (configured != null && configured is! bool) {
      throw const FormatException('configured');
    }
    if (interval == null) throw const FormatException('interval_hours');
    if (status == null) throw const FormatException('status');
    if (grace is! int || grace < 0) {
      throw const FormatException('grace_minutes');
    }
    return SafetyReminder(
      enabled: enabled,
      interval: interval,
      status: status,
      configured: configured as bool?,
      nextCheckInAt: _optionalDate(json, 'next_due_at'),
      lastCheckInAt: _optionalDate(json, 'last_check_in_at'),
      missedAlertSentAt: _optionalDate(json, 'missed_alert_sent_at'),
      graceMinutes: grace,
      clockOffset: serverTime.difference(receivedAt),
    );
  }

  /// On-device copy of a server state (see `SafetyReminderLocalStore`).
  Map<String, dynamic> toCacheJson() => {
    'enabled': enabled,
    'interval_hours': interval.hours,
    'status': status.wireValue,
    'configured': configured,
    'next_due_at': nextCheckInAt?.toUtc().toIso8601String(),
    'last_check_in_at': lastCheckInAt?.toUtc().toIso8601String(),
    'missed_alert_sent_at': missedAlertSentAt?.toUtc().toIso8601String(),
    'grace_minutes': graceMinutes,
    'clock_offset_ms': clockOffset.inMilliseconds,
  };

  factory SafetyReminder.fromCacheJson(Map<String, dynamic> json) {
    final enabled = json['enabled'];
    final interval = ReminderInterval.fromHours(json['interval_hours']);
    final status = SafetyReminderStatus.fromWire(json['status']);
    final grace = json['grace_minutes'];
    final offset = json['clock_offset_ms'];
    // Absent from copies cached before the field existed.
    final configured = json['configured'];
    if (enabled is! bool ||
        (configured != null && configured is! bool) ||
        interval == null ||
        status == null ||
        grace is! int ||
        offset is! int) {
      throw const FormatException('cached safety reminder');
    }
    return SafetyReminder(
      enabled: enabled,
      interval: interval,
      status: status,
      configured: configured as bool?,
      nextCheckInAt: _optionalDate(json, 'next_due_at'),
      lastCheckInAt: _optionalDate(json, 'last_check_in_at'),
      missedAlertSentAt: _optionalDate(json, 'missed_alert_sent_at'),
      graceMinutes: grace,
      clockOffset: Duration(milliseconds: offset),
    );
  }

  static DateTime _requiredDate(Map<String, dynamic> json, String key) =>
      _optionalDate(json, key) ?? (throw FormatException(key));

  static DateTime? _optionalDate(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) return null;
    final parsed = value is String ? DateTime.tryParse(value) : null;
    if (parsed == null) throw FormatException(key);
    return parsed.toLocal();
  }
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
