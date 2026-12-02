import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/subscription/domain/guardian_contact.dart';
import 'package:eyye24_app/features/subscription/presentation/providers/subscription_flow_controller.dart';

void main() {
  test('guardians are kept in flow state only', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c
        .read(subscriptionFlowProvider.notifier)
        .setGuardians(
          const GuardianContact(countryCode: '+91', number: '9876543210'),
          const GuardianContact(countryCode: '+91', number: '9123456780'),
        );
    expect(
      c.read(subscriptionFlowProvider).firstGuardian?.e164,
      '+919876543210',
    );
    expect(
      c.read(subscriptionFlowProvider).secondGuardian?.e164,
      '+919123456780',
    );
  });
}
