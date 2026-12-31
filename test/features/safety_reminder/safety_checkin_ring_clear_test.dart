import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/core/error/exceptions.dart';
import 'package:eyye24_app/core/storage/local_store.dart';
import 'package:eyye24_app/features/notifications/presentation/providers/notification_providers.dart';
import 'package:eyye24_app/features/safety_reminder/presentation/providers/safety_reminder_controller.dart';

import '../../support/demo_test_doubles.dart';
import '../family/family_test_doubles.dart';
import '../notifications/notification_test_doubles.dart';
import 'safety_reminder_test_doubles.dart';

/// "I'm safe" stops the "check in now" ring on this phone.
void main() {
  Future<(ProviderContainer, FakeLocalNotificationPresenter)> setUp(
    FakeSafetyReminderRemote remote,
  ) async {
    final presenter = FakeLocalNotificationPresenter();
    final container = ProviderContainer(
      overrides: [
        ...familyTestOverrides(FakeFamilyRemoteDataSource()),
        localStoreProvider.overrideWithValue(FakeLocalStore()),
        ...safetyReminderOverrides(remote),
        localNotificationPresenterProvider.overrideWithValue(presenter),
      ],
    );
    addTearDown(container.dispose);
    container.listen(safetyReminderProvider, (_, _) {});
    await container.read(safetyReminderProvider.future);
    return (container, presenter);
  }

  test('a recorded check-in clears the ring once', () async {
    final (container, presenter) = await setUp(
      FakeSafetyReminderRemote(reminder: serverReminder()),
    );
    expect(presenter.cancelCheckInRingCount, 0);
    final result = await container
        .read(safetyReminderProvider.notifier)
        .checkIn();
    expect(result.outcome, SafetyReminderOutcome.checkedIn);
    expect(presenter.cancelCheckInRingCount, 1);
  });

  test('a check-in the server refused leaves the ring', () async {
    final (container, presenter) = await setUp(
      FakeSafetyReminderRemote(reminder: serverReminder())
        ..failCheckIn.add(const ServerException('Off', statusCode: 409)),
    );
    await container.read(safetyReminderProvider.notifier).checkIn();
    expect(presenter.cancelCheckInRingCount, 0);
  });

  test('a problem clearing the ring never affects the check-in', () async {
    final (container, presenter) = await setUp(
      FakeSafetyReminderRemote(reminder: serverReminder()),
    );
    presenter.cancelCheckInRingError = StateError('plugin');
    final result = await container
        .read(safetyReminderProvider.notifier)
        .checkIn();
    expect(result.outcome, SafetyReminderOutcome.checkedIn);
  });
}
