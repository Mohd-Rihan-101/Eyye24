import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../data/payment_repository.dart';
import '../../data/payment_ui_preview.dart';
import '../../domain/payment.dart';
import '../../domain/subscription_plan.dart';
import '../providers/subscription_flow_controller.dart';
import '../widgets/subscription_widgets.dart';

/// Payment: order summary + payment method + Pay Now.
///
/// No payment is processed here — Pay Now delegates to
/// [SubscriptionFlowController.payNow], which uses the real
/// [PaymentRepository] once Razorpay is integrated. Until then only the
/// clearly marked development preview can continue (debug builds).
class PaymentScreen extends ConsumerWidget {
  const PaymentScreen({super.key});

  static const _methodIcons = {
    PaymentMethod.upi: Icons.qr_code_2_rounded,
    PaymentMethod.card: Icons.credit_card_rounded,
    PaymentMethod.netBanking: Icons.account_balance_rounded,
    PaymentMethod.wallet: Icons.account_balance_wallet_rounded,
  };

  Future<void> _payNow(BuildContext context, WidgetRef ref) async {
    final outcome = await ref.read(subscriptionFlowProvider.notifier).payNow();
    if (!context.mounted) return;
    switch (outcome) {
      case PayNowOutcome.confirmed:
      case PayNowOutcome.uiPreview:
        // go(), not push(): a finished checkout must not be re-entered via
        // Back (Payment Success handles Back itself).
        context.go(RoutePaths.securityPaymentSuccess);
      case PayNowOutcome.invalid:
      case PayNowOutcome.failed:
      case PayNowOutcome.cancelled:
      case PayNowOutcome.busy:
        break; // Errors render from state; stay here.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(subscriptionFlowProvider);
    final controller = ref.read(subscriptionFlowProvider.notifier);
    final amount = flow.amount;
    final showPreviewNotice =
        paymentUiPreviewEnabled && ref.watch(paymentRepositoryProvider) == null;

    return PopScope(
      canPop: !flow.isProcessing,
      child: AuthLayout(
        compact: true,
        showBack: true,
        children: [
          const SubscriptionHeading(
            title: 'Payment',
            subtitle: 'Review your plan and choose how you’d like to pay.',
          ),
          const SizedBox(height: 20),
          if (amount == null)
            const AppCard(
              radius: 20,
              child: Text(
                'No plan selected. Go back and choose a plan to continue.',
              ),
            )
          else
            _OrderSummaryCard(
              planName: flow.plan.planName,
              cycle: flow.cycle!,
              amount: amount,
            ),
          const SizedBox(height: 24),
          Text('Payment Method', style: AppTextStyles.titleMedium),
          const SizedBox(height: 10),
          for (final method in PaymentMethod.values) ...[
            SubscriptionOptionCard(
              title: method.label,
              leading: AppIconBadge(
                icon: _methodIcons[method]!,
                size: AppIconBadgeSize.small,
                background: AppColors.navySoft,
                foreground: AppColors.navy,
              ),
              selected: flow.paymentMethod == method,
              onTap: flow.isProcessing
                  ? null
                  : () => controller.selectPaymentMethod(method),
            ),
            const SizedBox(height: 10),
          ],
          if (flow.showPaymentMethodError)
            const SubscriptionErrorText('Select a payment method'),
          if (flow.paymentError != null)
            SubscriptionErrorText(flow.paymentError!),
          if (showPreviewNotice) ...[
            const SizedBox(height: 8),
            const _PreviewNotice(),
          ],
          const SizedBox(height: 20),
          AuthButton(
            label: 'Pay Now',
            loading: flow.isProcessing,
            onPressed: amount == null ? null : () => _payNow(context, ref),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.lock_rounded,
                size: 14,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Payments will be processed securely by Razorpay',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodySmall,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Navy summary card — the app's high-contrast surface (as on Home).
class _OrderSummaryCard extends StatelessWidget {
  const _OrderSummaryCard({
    required this.planName,
    required this.cycle,
    required this.amount,
  });

  final String planName;
  final BillingCycle cycle;
  final int amount;

  @override
  Widget build(BuildContext context) => AppCard(
    tone: AppCardTone.navy,
    radius: 22,
    padding: const EdgeInsets.all(18),
    child: Column(
      children: [
        SummaryRow(label: 'Plan', value: planName, onDark: true),
        const SizedBox(height: 10),
        SummaryRow(label: 'Billing Cycle', value: cycle.label, onDark: true),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Divider(
            height: 1,
            color: AppColors.textOnDark.withValues(alpha: 0.18),
          ),
        ),
        SummaryRow(
          label: 'Amount',
          value: '${formatRupees(amount)} / ${cycle.periodLabel}',
          onDark: true,
          emphasize: true,
        ),
      ],
    ),
  );
}

/// Development-only notice: this build cannot take real payments yet.
class _PreviewNotice extends StatelessWidget {
  const _PreviewNotice();

  @override
  Widget build(BuildContext context) => AppCard(
    tone: AppCardTone.warning,
    radius: 16,
    padding: const EdgeInsets.all(12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(
          Icons.info_outline_rounded,
          size: 18,
          color: AppColors.warning,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Development preview: Razorpay checkout isn’t connected yet. '
            'Pay Now won’t charge you.',
            style: AppTextStyles.bodySmall.copyWith(
              height: 1.4,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    ),
  );
}
