import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../domain/subscription_plan.dart';
import '../providers/subscription_flow_controller.dart';
import '../providers/subscription_flow_state.dart';
import '../widgets/subscription_widgets.dart';

/// Payment Success.
///
/// Shows a transaction ID only for a backend-verified payment
/// ([CheckoutCompletion.confirmed]). In the development UI preview it says
/// plainly that no payment was processed. Back and "Go to Home" both
/// return to Home and clear the flow.
class PaymentSuccessScreen extends ConsumerWidget {
  const PaymentSuccessScreen({super.key});

  void _goHome(BuildContext context, WidgetRef ref) {
    ref.read(subscriptionFlowProvider.notifier).reset();
    context.go(RoutePaths.home);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(subscriptionFlowProvider);
    final isPreview = flow.completion == CheckoutCompletion.uiPreview;
    final amount = flow.amount;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goHome(context, ref);
      },
      child: AuthLayout(
        compact: true,
        children: [
          const SizedBox(height: 8),
          const Center(child: _SuccessMark()),
          const SizedBox(height: 20),
          if (isPreview) ...[
            const Center(
              child: AppBadge(
                label: 'UI PREVIEW',
                color: AppColors.warningSoft,
              ),
            ),
            const SizedBox(height: 10),
          ],
          const Center(
            child: Text(
              'Payment Successful',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 6),
          const Center(
            child: Text(
              'Welcome to EYYE24!',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: AppColors.textSecondary),
            ),
          ),
          if (isPreview) ...[
            const SizedBox(height: 18),
            AppCard(
              tone: AppCardTone.warning,
              radius: 16,
              padding: const EdgeInsets.all(12),
              child: Text(
                'This is a development preview. No payment was processed '
                'and no subscription has been activated.',
                textAlign: TextAlign.center,
                style: AppTextStyles.bodySmall.copyWith(
                  height: 1.4,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
          const SizedBox(height: 20),
          AppCard(
            radius: 20,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SummaryRow(label: 'Plan', value: flow.plan.planName),
                const SizedBox(height: 10),
                SummaryRow(
                  label: 'Billing Cycle',
                  value: flow.cycle?.label ?? '—',
                ),
                const SizedBox(height: 10),
                SummaryRow(
                  label: 'Amount',
                  value: amount == null ? '—' : formatRupees(amount),
                  emphasize: true,
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Divider(height: 1),
                ),
                Text(
                  'Transaction ID',
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  flow.transactionId ??
                      'Transaction ID will appear after successful Razorpay '
                          'payment.',
                  style: flow.transactionId != null
                      ? AppTextStyles.titleMedium
                      : AppTextStyles.bodySmall.copyWith(height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          AuthOutlinedButton(
            label: 'Manage Subscription',
            onPressed: () => ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                const SnackBar(
                  content: Text(
                    'Subscription management is coming next — not connected '
                    'yet.',
                  ),
                ),
              ),
          ),
          const SizedBox(height: 12),
          AuthButton(
            label: 'Go to Home',
            onPressed: () => _goHome(context, ref),
          ),
        ],
      ),
    );
  }
}

/// Green check inside two soft success rings.
class _SuccessMark extends StatelessWidget {
  const _SuccessMark();

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduceMotion ? 1 : 0.7, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: Container(
        width: 96,
        height: 96,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.successSoft,
        ),
        alignment: Alignment.center,
        child: Container(
          width: 64,
          height: 64,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.success,
          ),
          child: const Icon(
            Icons.check_rounded,
            size: 38,
            color: AppColors.textOnPrimary,
            semanticLabel: 'Success',
          ),
        ),
      ),
    );
  }
}
