import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../domain/subscription_plan.dart';
import '../providers/subscription_flow_controller.dart';
import '../widgets/subscription_widgets.dart';

/// Choose Plan: Individual/Family, then Monthly/Yearly.
///
/// Static plan data (see [PlanType]); no API. Family pricing is not
/// configured yet, so selecting Family shows an honest notice and Continue
/// stays disabled.
class ChoosePlanScreen extends ConsumerWidget {
  const ChoosePlanScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(subscriptionFlowProvider);
    final controller = ref.read(subscriptionFlowProvider.notifier);
    final plan = flow.plan;

    return AuthLayout(
      compact: true,
      showBack: true,
      children: [
        const SubscriptionHeading(
          title: 'Choose Your Plan',
          subtitle: 'Select a plan and billing cycle to continue.',
        ),
        const SizedBox(height: 20),
        _PlanTypeToggle(value: plan, onChanged: controller.selectPlan),
        const SizedBox(height: 16),
        if (plan.isPurchasable) ...[
          _PlanFeaturesCard(plan: plan),
          const SizedBox(height: 20),
          Text('Billing Cycle', style: AppTextStyles.titleMedium),
          const SizedBox(height: 10),
          for (final cycle in BillingCycle.values) ...[
            SubscriptionOptionCard(
              title:
                  '${formatRupees(plan.priceFor(cycle)!)} / '
                  '${cycle.periodLabel}',
              subtitle: cycle.label,
              selected: flow.cycle == cycle,
              onTap: () => controller.selectCycle(cycle),
              trailing:
                  cycle == BillingCycle.yearly &&
                      plan.yearlySavingsPercent != null
                  ? AppBadge(
                      label: 'Save ${plan.yearlySavingsPercent}%',
                      color: AppColors.successSoft,
                    )
                  : null,
            ),
            const SizedBox(height: 10),
          ],
        ] else
          _PricingPendingCard(plan: plan),
        const SizedBox(height: 18),
        AuthButton(
          label: 'Continue',
          onPressed: flow.canContinueToPayment
              ? () => context.push(RoutePaths.securityPayment)
              : null,
        ),
      ],
    );
  }
}

/// Two-segment pill toggle (Individual | Family).
class _PlanTypeToggle extends StatelessWidget {
  const _PlanTypeToggle({required this.value, required this.onChanged});

  final PlanType value;
  final ValueChanged<PlanType> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: AppColors.surfaceAlt,
      borderRadius: BorderRadius.circular(AppConstants.radiusPill),
      border: Border.all(color: AppColors.border),
    ),
    child: Row(
      children: [
        for (final plan in PlanType.values)
          Expanded(
            child: Semantics(
              button: true,
              selected: plan == value,
              label: '${plan.label} plan',
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () => onChanged(plan),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  decoration: BoxDecoration(
                    color: plan == value ? AppColors.surface : null,
                    borderRadius: BorderRadius.circular(
                      AppConstants.radiusPill,
                    ),
                    border: plan == value
                        ? Border.all(color: AppColors.primary, width: 1.5)
                        : null,
                  ),
                  child: Text(
                    plan.label,
                    textAlign: TextAlign.center,
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.w700,
                      color: plan == value
                          ? AppColors.primary
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _PlanFeaturesCard extends StatelessWidget {
  const _PlanFeaturesCard({required this.plan});
  final PlanType plan;

  @override
  Widget build(BuildContext context) => AppCard(
    radius: 20,
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const AppIconBadge(
              icon: Icons.workspace_premium_rounded,
              size: AppIconBadgeSize.small,
              background: AppColors.navySoft,
              foreground: AppColors.navy,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(plan.planName, style: AppTextStyles.titleMedium),
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (final feature in plan.features)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  size: 18,
                  color: AppColors.success,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    feature,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// Shown for a plan whose pricing isn't configured (currently Family).
class _PricingPendingCard extends StatelessWidget {
  const _PricingPendingCard({required this.plan});
  final PlanType plan;

  @override
  Widget build(BuildContext context) => AppCard(
    radius: 20,
    padding: const EdgeInsets.all(16),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AppIconBadge(
          icon: Icons.groups_rounded,
          size: AppIconBadgeSize.small,
          background: AppColors.navySoft,
          foreground: AppColors.navy,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(plan.planName, style: AppTextStyles.titleMedium),
              const SizedBox(height: 4),
              Text(
                'Pricing for the ${plan.planName} hasn’t been announced '
                'yet. It will be available here once confirmed.',
                style: AppTextStyles.bodySmall.copyWith(height: 1.45),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
