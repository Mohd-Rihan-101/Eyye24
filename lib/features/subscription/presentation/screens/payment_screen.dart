import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../data/local_demo_payment_gateway.dart';
import '../../domain/payment.dart';
import '../../domain/plan_checkout.dart';
import '../../domain/subscription_plan.dart';
import '../models/plan_option.dart';
import '../providers/plan_purchase_controller.dart';
import '../providers/selected_plan_option_provider.dart';
import '../providers/subscription_flow_controller.dart';
import '../widgets/subscription_widgets.dart';

/// Payment: summary of the plan picked on Choose Plan, then pay.
///
/// Pay goes through [PlanPurchaseController] and the configured
/// [PlanPaymentGateway]. Today that is the LOCAL DEMO gateway, so the
/// button and a notice say "Demo", a confirmation dialog states that no
/// real money will be deducted, and nothing external (Razorpay, UPI,
/// banking apps) is ever opened. The payment-method list and the Razorpay
/// line are shown only for a real gateway.
class PaymentScreen extends ConsumerWidget {
  const PaymentScreen({super.key});

  static const _methodIcons = {
    PaymentMethod.upi: Icons.qr_code_2_rounded,
    PaymentMethod.card: Icons.credit_card_rounded,
    PaymentMethod.netBanking: Icons.account_balance_rounded,
    PaymentMethod.wallet: Icons.account_balance_wallet_rounded,
  };

  Future<void> _pay(
    BuildContext context,
    WidgetRef ref,
    PlanOption option,
    PlanPaymentGateway gateway,
  ) async {
    final purchase = ref.read(planPurchaseProvider.notifier)..clearError();
    if (gateway.isDemo && !await _confirmDemoPayment(context, option)) {
      return; // Cancelled: nothing is saved.
    }
    final outcome = await purchase.purchase(option);
    if (!context.mounted) return;
    if (outcome == PlanPurchaseOutcome.activated) {
      // go(), not push(): a finished checkout must not be re-entered via
      // Back. The demo gateway is the only one today, so its labelled
      // success screen is the only destination.
      context.go(RoutePaths.securityDemoPaymentSuccess);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(subscriptionFlowProvider);
    final controller = ref.read(subscriptionFlowProvider.notifier);
    final option = ref.watch(selectedPlanOptionProvider);
    final gateway = ref.watch(planPaymentGatewayProvider);
    final purchase = ref.watch(planPurchaseProvider);
    final isDemo = gateway.isDemo;

    return PopScope(
      canPop: !purchase.isProcessing,
      child: AuthLayout(
        compact: true,
        showBack: true,
        children: [
          SubscriptionHeading(
            title: 'Payment',
            subtitle: isDemo
                ? 'Review your plan before the demo payment.'
                : 'Review your plan and choose how you’d like to pay.',
          ),
          const SizedBox(height: 20),
          if (option == null)
            const AppCard(
              radius: 20,
              child: Text(
                'No plan selected. Go back and choose a plan to continue.',
              ),
            )
          else
            _OrderSummaryCard(option: option),
          const SizedBox(height: 20),
          if (isDemo)
            const _DemoModeNotice()
          else ...[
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
                onTap: purchase.isProcessing
                    ? null
                    : () => controller.selectPaymentMethod(method),
              ),
              const SizedBox(height: 10),
            ],
          ],
          if (purchase.error != null) SubscriptionErrorText(purchase.error!),
          const SizedBox(height: 20),
          AuthButton(
            label: option != null && isDemo
                ? 'Pay ${formatRupees(option.priceRupees)} (Demo)'
                : 'Pay Now',
            loading: purchase.isProcessing,
            onPressed: option == null
                ? null
                : () => _pay(context, ref, option, gateway),
          ),
          if (!isDemo) ...[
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
        ],
      ),
    );
  }
}

/// "Demo Payment" confirmation. True only when the user confirms; Cancel
/// or dismissing it is false.
Future<bool> _confirmDemoPayment(
  BuildContext context,
  PlanOption option,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Demo Payment'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'No real money will be deducted.',
            style: AppTextStyles.bodyMedium.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'This simulates a payment on this device only.',
            style: AppTextStyles.bodySmall,
          ),
          const SizedBox(height: 16),
          SummaryRow(label: 'Plan', value: option.name),
          const SizedBox(height: 8),
          SummaryRow(
            label: 'Amount',
            value: formatRupees(option.priceRupees),
            emphasize: true,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Confirm Demo Payment'),
        ),
      ],
    ),
  );
  return confirmed == true;
}

/// Navy summary card — the app's high-contrast surface (as on Home).
class _OrderSummaryCard extends StatelessWidget {
  const _OrderSummaryCard({required this.option});

  final PlanOption option;

  @override
  Widget build(BuildContext context) => AppCard(
    tone: AppCardTone.navy,
    radius: 22,
    padding: const EdgeInsets.all(18),
    child: Column(
      children: [
        SummaryRow(label: 'Plan', value: option.name, onDark: true),
        const SizedBox(height: 10),
        SummaryRow(
          label: 'Duration',
          value: option.durationLabel,
          onDark: true,
        ),
        const SizedBox(height: 10),
        SummaryRow(label: 'Users', value: option.usersLabel, onDark: true),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Divider(
            height: 1,
            color: AppColors.textOnDark.withValues(alpha: 0.18),
          ),
        ),
        SummaryRow(
          label: 'Amount',
          value: formatRupees(option.priceRupees),
          onDark: true,
          emphasize: true,
        ),
      ],
    ),
  );
}

/// Always shown with the local demo gateway: this is not a real payment.
class _DemoModeNotice extends StatelessWidget {
  const _DemoModeNotice();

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
            'Demo mode: payment is simulated on this device. No real money '
            'will be deducted and no payment app will open.',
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
