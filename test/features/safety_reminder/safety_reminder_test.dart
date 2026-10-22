import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/theme/app_theme.dart';
import 'package:eyye24_app/features/safety_reminder/domain/safety_reminder.dart';
import 'package:eyye24_app/features/safety_reminder/presentation/providers/safety_reminder_controller.dart';
import 'package:eyye24_app/features/safety_reminder/presentation/screens/safety_reminder_screen.dart';

void main() {
  test('formatCheckInTime labels today/tomorrow in 12-hour time', () {
    final now = DateTime(2026, 10, 7, 9, 0);
    expect(
      formatCheckInTime(DateTime(2026, 10, 7, 18, 5), now: now),
      'Today, 6:05 PM',
    );
    expect(
      formatCheckInTime(DateTime(2026, 10, 8, 0, 30), now: now),
      'Tomorrow, 12:30 AM',
    );
  });

  test('saving schedules the next check-in; turning off clears it', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(safetyReminderProvider.notifier);

    expect(container.read(safetyReminderProvider).isConfigured, isFalse);

    controller.save(enabled: true, interval: ReminderInterval.sixHours);
    var state = container.read(safetyReminderProvider);
    expect(state.isActive, isTrue);
    expect(state.interval, ReminderInterval.sixHours);
    expect(state.nextCheckInAt, isNotNull);

    controller.checkIn();
    expect(container.read(safetyReminderProvider).lastCheckInAt, isNotNull);

    controller.save(enabled: false, interval: ReminderInterval.sixHours);
    state = container.read(safetyReminderProvider);
    expect(state.isConfigured, isTrue);
    expect(state.isActive, isFalse);
    expect(state.nextCheckInAt, isNull);
  });

  testWidgets('screen shows controls, status and fits a small screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light,
          home: const SafetyReminderScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Stay connected with regular check-ins.'), findsOneWidget);
    expect(find.text('Enable Safety Reminder'), findsOneWidget);
    expect(find.text('Every 6 hours'), findsOneWidget);
    expect(find.text('Every 12 hours'), findsOneWidget);
    expect(find.text('Every 24 hours'), findsOneWidget);
    expect(find.text('Not set'), findsOneWidget);
    expect(find.text('Save Reminder'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
