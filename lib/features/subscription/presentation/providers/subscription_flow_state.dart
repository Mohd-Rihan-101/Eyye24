import '../../domain/guardian_contact.dart';

/// In-memory state for the Security & Subscription flow: the two guardian
/// contacts entered on Uninstall Protection.
///
/// Nothing here is persisted or sent to a backend (no guardian-contacts API
/// exists yet): the contacts live only for the duration of the app session.
/// Plan selection and payment live elsewhere (`selectedPlanOptionProvider`,
/// `PlanPurchaseController`).
class SubscriptionFlowState {
  const SubscriptionFlowState({this.firstGuardian, this.secondGuardian});

  final GuardianContact? firstGuardian;
  final GuardianContact? secondGuardian;

  SubscriptionFlowState copyWith({
    GuardianContact? firstGuardian,
    GuardianContact? secondGuardian,
  }) => SubscriptionFlowState(
    firstGuardian: firstGuardian ?? this.firstGuardian,
    secondGuardian: secondGuardian ?? this.secondGuardian,
  );
}
