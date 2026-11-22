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
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../data/local_subscription_repository.dart';
import '../../domain/subscription_plan.dart';
import '../../domain/user_subscription.dart';
import '../models/plan_option.dart';
import '../providers/plan_prompt_controller.dart';
import '../providers/selected_plan_option_provider.dart';
import '../providers/subscription_status_provider.dart';
import '../utils/subscription_dates.dart';
import '../widgets/subscription_widgets.dart';

/// Choose Plan: the two website plans (Trial, Family Plan – 2 Member).
///
/// Client-side plan data from [planOptions]; no API. Selecting a plan only
/// updates [selectedPlanOptionProvider] — nothing is activated until the
/// payment is confirmed. Continue opens Payment.
///
/// Buying is OPTIONAL: the × (top right) always closes the screen without
/// touching the subscription. Opened automatically at launch (the plan
/// prompt — it is then the root of the stack) × and system Back go Home;
/// opened from Profile or elsewhere they return to the previous screen.
/// With an active subscription it shows the current plan and doesn't
/// offer another purchase.
class ChoosePlanScreen extends ConsumerWidget {
  const ChoosePlanScreen({super.key});

  /// Skip: no subscription is created or changed, and this launch won't
  /// prompt again (see [PlanPromptController]).
  static void _close(BuildContext context, WidgetRef ref) {
    ref.read(planPromptProvider.notifier).dismiss();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RoutePaths.home);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedPlanOptionProvider);
    final controller = ref.read(selectedPlanOptionProvider.notifier);
    final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
    final status = ref.watch(subscriptionStatusProvider);
    final now = ref.read(subscriptionClockProvider)();
    final subscription = status.value?.userId == userId ? status.value : null;
    final isActive =
        userId != null && (subscription?.isActiveFor(userId, now) ?? false);

    return PopScope(
      // At the root (the launch prompt) Back means "skip", not "exit app".
      canPop: context.canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close(context, ref);
      },
      child: Stack(
        children: [
          AuthLayout(
            compact: true,
            children: [
              // Room for the × so it never overlaps the title.
              const SizedBox(height: 40),
              const SubscriptionHeading(
                title: 'Choose Your Plan',
                subtitle:
                    'Select the safety plan that suits you and your family.',
              ),
              const SizedBox(height: 20),
              if (subscription != null) ...[
                _CurrentPlanCard(
                  subscription: subscription,
                  isActive: isActive,
                ),
                const SizedBox(height: 16),
              ],
              for (final option in planOptions) ...[
                _PlanCard(
                  option: option,
                  selected: !isActive && selected?.id == option.id,
                  onTap: isActive ? null : () => controller.select(option),
                ),
                const SizedBox(height: 14),
              ],
              const SizedBox(height: 4),
              if (isActive)
                Text(
                  'Your plan is active. You can choose a new plan after it '
                  'expires.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodySmall,
                )
              else
                AuthButton(
                  label: 'Continue',
                  onPressed: selected == null || status.isLoading
                      ? null
                      : () => context.push(RoutePaths.securityPayment),
                ),
            ],
          ),
          Positioned(
            top: 0,
            right: 0,
            child: SafeArea(
              left: false,
              bottom: false,
              child: Padding(
                // Same inset as AuthLayout's back arrow (top 4, side 12).
                padding: const EdgeInsets.only(top: 4, right: 12),
                child: _CloseButton(onPressed: () => _close(context, ref)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The × in a small white circle, so it stays legible over content that
/// scrolls beneath it. 48 dp tap target.
class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    shape: const CircleBorder(side: BorderSide(color: AppColors.border)),
    child: IconButton(
      key: const ValueKey('close-plans'),
      tooltip: 'Close subscription plans',
      style: IconButton.styleFrom(minimumSize: const Size.square(48)),
      icon: const Icon(Icons.close_rounded, color: AppColors.textPrimary),
      onPressed: onPressed,
    ),
  );
}

/// The account's saved plan: active (with its end date) or expired.
class _CurrentPlanCard extends StatelessWidget {
  const _CurrentPlanCard({required this.subscription, required this.isActive});

  final UserSubscription subscription;
  final bool isActive;

  @override
  Widget build(BuildContext context) => AppCard(
    key: const ValueKey('current-plan'),
    tone: isActive ? AppCardTone.success : AppCardTone.warning,
    radius: 20,
    padding: const EdgeInsets.all(14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          isActive ? Icons.verified_rounded : Icons.history_rounded,
          size: 22,
          color: isActive ? AppColors.success : AppColors.warning,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isActive ? 'Your current plan' : 'Your plan has expired',
                style: AppTextStyles.bodySmall,
              ),
              const SizedBox(height: 2),
              Text(subscription.planName, style: AppTextStyles.titleMedium),
              const SizedBox(height: 4),
              Text(
                isActive
                    ? 'Active until '
                          '${formatSubscriptionDateTime(subscription.expiresAt)}'
                    : 'Expired on '
                          '${formatSubscriptionDateTime(subscription.expiresAt)}'
                          '. Choose a plan to continue.',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        if (subscription.isLocalDemo) ...[
          const SizedBox(width: 8),
          const AppBadge(label: 'DEMO', color: AppColors.warningSoft),
        ],
      ],
    ),
  );
}

/// One plan: name, price per duration, duration/users chips, description
/// and features. Selected = brand outline, soft tint and a light lift.
class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final PlanOption option;
  final bool selected;

  /// Null while the account already has an active plan.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(20);
    return Semantics(
      key: ValueKey('plan-${option.id}'),
      button: true,
      selected: selected,
      container: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: selected ? AppColors.primarySoft : AppColors.surface,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(
                  color: selected ? AppColors.primary : AppColors.border,
                  width: selected ? 1.5 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AppIconBadge(
                        icon: option.icon,
                        size: AppIconBadgeSize.small,
                        background: selected
                            ? AppColors.primaryLight
                            : AppColors.navySoft,
                        foreground: selected
                            ? AppColors.primary
                            : AppColors.navy,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          option.name,
                          style: AppTextStyles.titleMedium,
                        ),
                      ),
                      const SizedBox(width: 12),
                      SubscriptionRadioDot(selected: selected),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: formatRupees(option.priceRupees),
                          style: AppTextStyles.headlineMedium.copyWith(
                            color: AppColors.primary,
                          ),
                        ),
                        TextSpan(
                          text: ' / ${option.durationLabel}',
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _PlanChip(
                        icon: Icons.schedule_rounded,
                        label: option.durationLabel,
                      ),
                      _PlanChip(
                        icon: option.totalUsers == 1
                            ? Icons.person_rounded
                            : Icons.people_alt_rounded,
                        label: option.usersLabel,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    option.description,
                    style: AppTextStyles.bodySmall.copyWith(height: 1.45),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Divider(
                      height: 1,
                      color: selected
                          ? AppColors.primary.withValues(alpha: 0.18)
                          : AppColors.border,
                    ),
                  ),
                  for (final feature in option.features)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 1),
                            child: Icon(
                              Icons.check_circle_rounded,
                              size: 18,
                              color: AppColors.success,
                            ),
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
            ),
          ),
        ),
      ),
    );
  }
}

/// Small icon + label pill for duration and user count.
class _PlanChip extends StatelessWidget {
  const _PlanChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: AppColors.surfaceAlt,
      borderRadius: BorderRadius.circular(AppConstants.radiusPill),
      border: Border.all(color: AppColors.border),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: AppColors.navy),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTextStyles.bodySmall.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    ),
  );
}
