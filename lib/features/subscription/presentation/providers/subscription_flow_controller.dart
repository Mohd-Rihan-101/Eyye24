import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/guardian_contact.dart';
import 'subscription_flow_state.dart';

/// Holds the guardian contacts of the Security & Subscription flow
/// (Uninstall Protection, shown again on Privacy & Security).
///
/// UI/state only: no API calls. Payment is handled by
/// `PlanPurchaseController` and the configured `PlanPaymentGateway`.
class SubscriptionFlowController extends Notifier<SubscriptionFlowState> {
  @override
  SubscriptionFlowState build() => const SubscriptionFlowState();

  /// Keeps both guardians for this flow only (not saved anywhere — no
  /// guardian-contacts API exists yet). Callers validate first with
  /// [validateGuardianPair].
  void setGuardians(GuardianContact first, GuardianContact second) {
    state = state.copyWith(firstGuardian: first, secondGuardian: second);
  }
}

/// Kept alive (not auto-disposed) so the guardians survive navigation.
final subscriptionFlowProvider =
    NotifierProvider<SubscriptionFlowController, SubscriptionFlowState>(
      SubscriptionFlowController.new,
    );
