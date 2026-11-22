import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/plan_option.dart';

/// The plan highlighted on Choose Plan — UI selection only.
///
/// Deliberately separate from [SubscriptionFlowController]: it does not
/// feed the payment request, so selecting a plan here never starts or
/// enables a payment. Kept alive because Payment reads it for its summary.
class SelectedPlanOptionController extends Notifier<PlanOption?> {
  @override
  PlanOption? build() => null;

  void select(PlanOption option) => state = option;
}

final selectedPlanOptionProvider =
    NotifierProvider<SelectedPlanOptionController, PlanOption?>(
      SelectedPlanOptionController.new,
    );
