import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../data/payment_providers.dart';
import '../../domain/payment_provider.dart';
import '../../domain/plan_checkout.dart';
import '../../domain/plan_option.dart';
import '../providers/plan_purchase_controller.dart';
import '../providers/selected_plan_option_provider.dart';
import '../widgets/subscription_widgets.dart';

/// Payment: summary of the plan picked on Choose Plan, then pay.
///
/// Pay goes through [PlanPurchaseController] and the configured
/// [PlanPaymentGateway]:
///  * LOCAL DEMO (development builds without `EYYE24_RAZORPAY_TEST`; never
///    in production): the button and a notice say "Demo", a confirmation
///    dialog states that no real money will be deducted, and nothing
///    external is ever opened.
///  * RAZORPAY (`EYYE24_RAZORPAY_TEST=true` in development; always in
///    production): Pay Now asks the backend for an order and opens Razorpay
///    Standard Checkout with the backend's key. The "TEST MODE" notice is
///    shown only for a `rzp_test_` key (always outside production); nothing
///    test-related for a live key. Only a backend-verified, backend-active
///    subscription leads to Payment Success; a failure offers Retry, a
///    cancel stays here, an unconfirmed payment offers "Check Payment
///    Status", and a 409 (plan already active) shows a calm notice.
///  * UNAVAILABLE (unsupported platform): Pay is disabled with a notice.
class PaymentScreen extends ConsumerStatefulWidget {
  const PaymentScreen({super.key});

  @override
  ConsumerState<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends ConsumerState<PaymentScreen> {
  @override
  void initState() {
    super.initState();
    // Returning to Payment with a payment still awaiting the backend (app
    // killed, network lost after paying): ask the server once, right away.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final pending = await ref.read(pendingPaymentOrderProvider.future);
      if (!mounted || pending == null || !pending.isAwaitingConfirmation) {
        return;
      }
      await _checkStatus(context, ref, ref.read(planPaymentGatewayProvider));
    });
  }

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
      _goToSuccess(context, gateway);
    }
  }

  Future<void> _checkStatus(
    BuildContext context,
    WidgetRef ref,
    PlanPaymentGateway gateway,
  ) async {
    final outcome = await ref.read(planPurchaseProvider.notifier).checkStatus();
    if (!context.mounted) return;
    if (outcome == PlanPurchaseOutcome.activated) {
      _goToSuccess(context, gateway);
    }
  }

  /// go(), not push(): a finished checkout must not be re-entered via Back.
  static void _goToSuccess(BuildContext context, PlanPaymentGateway gateway) {
    context.go(
      gateway.isDemo
          ? RoutePaths.securityDemoPaymentSuccess
          : RoutePaths.securityPaymentConfirmed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final option = ref.watch(selectedPlanOptionProvider);
    final gateway = ref.watch(planPaymentGatewayProvider);
    final provider = ref.watch(paymentProviderProvider);
    final purchase = ref.watch(planPurchaseProvider);
    final isDemo = gateway.isDemo;
    final isRazorpay = !isDemo && provider == PaymentProvider.razorpay;
    final pendingOrder = ref.watch(pendingPaymentOrderProvider).value;
    // Only a payment the backend still has to settle — not an order kept
    // after a cancel or failure (that one is simply reused by Pay Now).
    final awaitingConfirmation =
        isRazorpay &&
        (purchase.isPending || (pendingOrder?.isAwaitingConfirmation ?? false));
    // Test-mode texts only for a TEST key. Outside production only test
    // keys are accepted, so they always apply there. In production the key
    // is known once an order exists (the stored order keeps its public key
    // id); a live key — or no order yet — shows nothing test-related.
    final showTestNotice =
        isRazorpay &&
        (!ref.watch(isProductionBuildProvider) ||
            (pendingOrder?.toOrder().isTestKey ?? false));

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
                : 'Review your plan, then pay securely with Razorpay.',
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
          else if (showTestNotice)
            const _PaymentNotice(
              key: ValueKey('razorpay-test-mode'),
              tone: AppCardTone.warning,
              icon: Icons.science_outlined,
              text:
                  'Razorpay TEST MODE: no real money will be charged. Use '
                  'Razorpay test cards or test UPI IDs only.',
            )
          else if (!isRazorpay)
            const _PaymentNotice(
              key: ValueKey('payment-unavailable'),
              tone: AppCardTone.warning,
              icon: Icons.block_rounded,
              text:
                  'Online payment is not available in this version of the '
                  'app.',
            ),
          if (awaitingConfirmation) ...[
            const SizedBox(height: 12),
            _PaymentNotice(
              key: const ValueKey('payment-pending'),
              tone: AppCardTone.warning,
              icon: Icons.hourglass_top_rounded,
              text: purchase.isPending && purchase.notice != null
                  ? purchase.notice!
                  : 'A previous payment is still being confirmed. Please '
                        'check its status before paying again.',
            ),
          ] else if (purchase.notice != null) ...[
            const SizedBox(height: 12),
            _PaymentNotice(
              key: const ValueKey('payment-notice'),
              tone: AppCardTone.surface,
              icon: Icons.info_outline_rounded,
              text: purchase.notice!,
            ),
          ],
          if (purchase.error != null) SubscriptionErrorText(purchase.error!),
          const SizedBox(height: 20),
          AuthButton(
            label: option != null && isDemo
                ? 'Pay ${option.priceLabel} (Demo)'
                : purchase.error != null
                ? 'Retry Payment'
                : 'Pay Now',
            loading: purchase.isProcessing,
            onPressed:
                option == null ||
                    (!isDemo && !isRazorpay) ||
                    purchase.isAlreadyActive
                ? null
                : () => _pay(context, ref, option, gateway),
          ),
          if (awaitingConfirmation) ...[
            const SizedBox(height: 12),
            AuthOutlinedButton(
              label: 'Check Payment Status',
              onPressed: purchase.isProcessing
                  ? null
                  : () => _checkStatus(context, ref, gateway),
            ),
          ],
          if (isRazorpay) ...[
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
                    'Payments are processed securely by Razorpay',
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
            value: option.priceLabel,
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
          value: option.priceLabel,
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
  Widget build(BuildContext context) => const _PaymentNotice(
    tone: AppCardTone.warning,
    icon: Icons.info_outline_rounded,
    text:
        'Demo mode: payment is simulated on this device. No real money '
        'will be deducted and no payment app will open.',
  );
}

/// Icon + text notice card.
class _PaymentNotice extends StatelessWidget {
  const _PaymentNotice({
    super.key,
    required this.tone,
    required this.icon,
    required this.text,
  });

  final AppCardTone tone;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => AppCard(
    tone: tone,
    radius: 16,
    padding: const EdgeInsets.all(12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 18,
          color: tone == AppCardTone.warning
              ? AppColors.warning
              : AppColors.textSecondary,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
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
