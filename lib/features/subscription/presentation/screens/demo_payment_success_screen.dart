import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../auth/presentation/widgets/auth_layout.dart';
import '../../data/payment_providers.dart';
import '../../domain/plan_option.dart';
import '../providers/subscription_status_provider.dart';
import '../utils/subscription_dates.dart';
import '../widgets/subscription_widgets.dart';

/// Shown after a LOCAL DEMO payment. Says plainly — badge, title and
/// notice — that it was simulated and no money was deducted, then shows
/// the subscription just saved for this account. Back and "Continue to
/// Home" both go Home (never back into Payment). In a production build it
/// draws nothing and redirects Home.
class DemoPaymentSuccessScreen extends ConsumerWidget {
  const DemoPaymentSuccessScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Production never runs the demo, so this screen has nothing to show
    // there: if it is ever reached, nothing demo-related is drawn and the
    // user is sent Home.
    if (ref.watch(isProductionBuildProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) context.go(RoutePaths.home);
      });
      return const Scaffold(body: SizedBox.shrink());
    }
    final subscription = ref.watch(subscriptionStatusProvider).value;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go(RoutePaths.home);
      },
      child: AuthLayout(
        compact: true,
        children: [
          const SizedBox(height: 8),
          const Center(child: _DemoSuccessMark()),
          const SizedBox(height: 20),
          const Center(
            child: AppBadge(label: 'DEMO', color: AppColors.warningSoft),
          ),
          const SizedBox(height: 10),
          const Center(
            child: Text(
              'Demo Payment Successful',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 18),
          AppCard(
            tone: AppCardTone.warning,
            radius: 16,
            padding: const EdgeInsets.all(12),
            child: Text(
              'This was a demo payment on this device. No real money was '
              'deducted, and this plan is saved only on this phone.',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodySmall.copyWith(
                height: 1.4,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 20),
          if (subscription != null)
            AppCard(
              radius: 20,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SummaryRow(
                    label: 'Plan',
                    value: subscription.planName ?? '—',
                  ),
                  const SizedBox(height: 10),
                  SummaryRow(
                    label: 'Duration',
                    value: '${subscription.durationDays ?? '—'} Days',
                  ),
                  const SizedBox(height: 10),
                  SummaryRow(
                    label: 'Valid until',
                    value: switch (subscription.expiresAt) {
                      final expiry? => formatSubscriptionDateTime(expiry),
                      null => '—',
                    },
                  ),
                  const SizedBox(height: 10),
                  SummaryRow(
                    label: 'Amount (demo)',
                    value: formatPaise(subscription.amountPaise ?? 0),
                    emphasize: true,
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Divider(height: 1),
                  ),
                  Text(
                    'Demo transaction ID',
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    subscription.transactionId ?? '—',
                    style: AppTextStyles.titleMedium,
                  ),
                ],
              ),
            ),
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

/// Check mark in the attention (demo) palette, not the plain success one.
class _DemoSuccessMark extends StatelessWidget {
  const _DemoSuccessMark();

  @override
  Widget build(BuildContext context) => Container(
    width: 96,
    height: 96,
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      color: AppColors.warningSoft,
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
        semanticLabel: 'Demo payment successful',
      ),
    ),
  );
}
