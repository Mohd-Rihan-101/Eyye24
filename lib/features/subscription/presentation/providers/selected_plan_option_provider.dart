import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../domain/plan_option.dart';

/// The plan highlighted on Choose Plan — UI selection only.
///
/// Deliberately separate from [SubscriptionFlowController]: selecting a
/// plan here never starts or enables a payment. Kept alive because Payment
/// reads it for its summary; cleared when the signed-in account changes so
/// one account's choice is never shown to another.
class SelectedPlanOptionController extends Notifier<PlanOption?> {
  @override
  PlanOption? build() {
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    return null;
  }

  void select(PlanOption option) => state = option;
}

final selectedPlanOptionProvider =
    NotifierProvider<SelectedPlanOptionController, PlanOption?>(
      SelectedPlanOptionController.new,
    );
