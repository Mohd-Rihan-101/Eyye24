import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../data/local_subscription_repository.dart';
import '../../data/payment_providers.dart';
import '../../domain/plan_option.dart';
import '../providers/plan_purchase_controller.dart';
import '../providers/subscription_status_provider.dart';
import '../utils/subscription_dates.dart';
import '../widgets/subscription_widgets.dart';

/// Payment Success for a Razorpay payment (test or live key).
///
/// Shows only what the BACKEND reported — the active subscription in
/// [subscriptionStatusProvider] (`is_active: true`): plan, member limit,
/// start and expiry (dates only, see [formatSubscriptionDate]) and the
/// transaction ID. If no such active subscription is present it shows no
/// success at all. The "TEST MODE" badge and the "no real money" texts
/// appear only outside production, when the payment used a `rzp_test_` key
/// ([PlanPurchaseState.lastPaymentWasTest]); never in production. Back and
/// "Continue to Home" both go Home (never back into Payment).
class ConfirmedPaymentSuccessScreen extends ConsumerWidget {
  const ConfirmedPaymentSuccessScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
    final subscription = ref.watch(subscriptionStatusProvider).value;
    final now = ref.read(subscriptionClockProvider)();
    // Production accepts live keys only, so it never shows test texts.
    final isTest =
        !ref.watch(isProductionBuildProvider) &&
        ref.watch(planPurchaseProvider).lastPaymentWasTest;
    final confirmed =
        userId != null &&
            subscription != null &&
            subscription.isRazorpay &&
            subscription.isActiveFor(userId, now)
        ? subscription
        : null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go(RoutePaths.home);
      },
      child: AuthLayout(
        compact: true,
        children: [
          if (confirmed == null) ...[
            const SizedBox(height: 24),
            const AppCard(
              key: ValueKey('payment-not-confirmed'),
              tone: AppCardTone.warning,
              radius: 16,
              child: Text(
                'No confirmed payment to show. If you completed a payment, '
                'it may take a few minutes to be confirmed.',
                textAlign: TextAlign.center,
              ),
            ),
          ] else ...[
            const SizedBox(height: 8),
            const Center(child: _SuccessMark()),
            const SizedBox(height: 20),
            if (isTest) ...[
              const Center(
                child: AppBadge(
                  label: 'TEST MODE',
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
            Center(
              child: Text(
                isTest
                    ? 'Your plan is active. This was a Razorpay test-mode '
                          'payment — no real money was charged.'
                    : 'Your plan is active. Thank you for your payment.',
                textAlign: TextAlign.center,
                style: AppTextStyles.bodySmall.copyWith(height: 1.4),
              ),
            ),
            const SizedBox(height: 20),
            AppCard(
              radius: 20,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                // Only what is known: the backend's details when it sent
                // them, else the plan that was just bought.
                children: [
                  for (final (i, row) in [
                    if (confirmed.planName case final name?)
                      SummaryRow(label: 'Plan', value: name),
                    if (confirmed.totalUsers case final users?)
                      SummaryRow(
                        label: 'Members',
                        value: users == 1 ? '1 User' : '$users Users',
                      ),
                    if (confirmed.startedAt case final started?)
                      SummaryRow(
                        label: 'Started',
                        value: formatSubscriptionDate(started),
                      ),
                    if (confirmed.expiresAt case final expiry?)
                      SummaryRow(
                        label: 'Valid until',
                        value: formatSubscriptionDate(expiry),
                      )
                    else if (confirmed.durationDays case final days?)
                      SummaryRow(
                        label: 'Duration',
                        value: days == 1 ? '1 Day' : '$days Days',
                      ),
                    if (confirmed.amountPaise case final paise?)
                      SummaryRow(
                        label: isTest ? 'Amount (test)' : 'Amount',
                        value: formatPaise(paise),
                        emphasize: true,
                      ),
                  ].indexed) ...[if (i > 0) const SizedBox(height: 10), row],
                  if (confirmed.transactionId case final transaction?) ...[
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Divider(height: 1),
                    ),
                    Text(
                      'Payment ID',
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      transaction,
                      style: AppTextStyles.titleMedium,
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          AuthButton(
            label: 'Continue to Home',
            onPressed: () => context.go(RoutePaths.home),
          ),
        ],
      ),
    );
  }
}

class _SuccessMark extends StatelessWidget {
  const _SuccessMark();

  @override
  Widget build(BuildContext context) => Container(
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
        semanticLabel: 'Payment successful',
      ),
    ),
  );
}
