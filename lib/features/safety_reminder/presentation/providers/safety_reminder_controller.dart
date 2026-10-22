import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/safety_reminder.dart';

/// Local, in-memory Safety Reminder settings.
///
/// UI-only: nothing is persisted, sent to a backend, or scheduled as a real
/// notification. The Safety Reminder screen writes here and Home's card
/// reads from here. To connect the backend, persist/sync inside [save] and
/// [checkIn]; the state shape can stay as it is.
class SafetyReminderController extends Notifier<SafetyReminder> {
  @override
  SafetyReminder build() => const SafetyReminder();

  void save({required bool enabled, required ReminderInterval interval}) {
    state = SafetyReminder(
      isConfigured: true,
      enabled: enabled,
      interval: interval,
      nextCheckInAt: enabled ? DateTime.now().add(interval.duration) : null,
      lastCheckInAt: state.lastCheckInAt,
    );
  }

  /// Records an "I'm safe" check-in and schedules the next one.
  void checkIn() {
    if (!state.isActive) return;
    final now = DateTime.now();
    state = SafetyReminder(
      isConfigured: true,
      enabled: true,
      interval: state.interval,
      nextCheckInAt: now.add(state.interval.duration),
      lastCheckInAt: now,
    );
  }
}

final safetyReminderProvider =
    NotifierProvider<SafetyReminderController, SafetyReminder>(
      SafetyReminderController.new,
    );
