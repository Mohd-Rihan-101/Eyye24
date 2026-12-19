import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../family/presentation/providers/family_controller.dart';
import '../../../family/presentation/providers/family_state.dart';
import '../../data/local_subscription_repository.dart';
import '../../data/payment_providers.dart';
import '../../domain/user_subscription.dart';
import '../providers/plan_access_provider.dart';
import '../providers/subscription_status_provider.dart';
import '../utils/subscription_dates.dart';

/// Plan Status: where the plan routes send anyone who may not manage the
/// plan ([planAccessProvider] is not `admin`).
///
/// Fixed texts only, with no payment wording and no button that leads to a
/// purchase:
///  * role loading: a loader;
///  * role failed: an error with Retry (fail closed);
///  * no Safe Circle: Create / Join;
///  * member: "Your Safe Circle admin manages the plan." and the user's
///    OWN subscription, read-only, when they have one;
///  * admin (the role changed while open): one "View plans" button — no
///    automatic switch.
///
/// A payment the user already started (stored order awaiting the backend)
/// stays recoverable from here whatever the role: "Check payment status"
/// opens Payment, which is allowed for it.
///
/// Refreshes the Safe Circle list when opened, so a role changed elsewhere
/// is noticed (one shared `GET /families`).
class PlanStatusScreen extends ConsumerStatefulWidget {
  const PlanStatusScreen({super.key});

  static const String loadErrorText =
      'We couldn’t check your Safe Circle role. Please try again.';

  @override
  ConsumerState<PlanStatusScreen> createState() => _PlanStatusScreenState();
}

class _PlanStatusScreenState extends ConsumerState<PlanStatusScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      if (ref.read(familyProvider).listStatus == FamilyListStatus.loaded) {
        ref.read(familyProvider.notifier).loadFamilies();
      }
    });
  }

  void _home() => context.go(RoutePaths.home);

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(planAccessProvider);
    final pendingOrder = ref.watch(pendingPaymentOrderProvider).value;
    final awaitingPayment = pendingOrder?.isAwaitingConfirmation ?? false;

    final content = switch (access) {
      PlanAccess.loading => const [
        Padding(
          key: ValueKey('plan-status-loading'),
          padding: EdgeInsets.symmetric(vertical: 48),
          child: AppLoader(),
        ),
      ],
      PlanAccess.error => [
        AppErrorView(
          key: const ValueKey('plan-status-error'),
          message: PlanStatusScreen.loadErrorText,
          onRetry: ref.read(familyProvider.notifier).loadFamilies,
        ),
      ],
      PlanAccess.noCircle => [
        const _Message(
          key: ValueKey('plan-status-no-circle'),
          title: 'No Safe Circle yet',
          body: 'Create or join a Safe Circle to get started.',
        ),
        const SizedBox(height: 16),
        const _OwnSubscription(),
        AppButton(
          label: 'Create Safe Circle',
          onPressed: () => context.push(RoutePaths.familyCreate),
        ),
        const SizedBox(height: 12),
        AppButton(
          label: 'Join with a code',
          variant: AppButtonVariant.outlined,
          onPressed: () => context.push(RoutePaths.familySetupJoin),
        ),
      ],
      PlanAccess.member => [
        const _Message(
          key: ValueKey('plan-status-member'),
          title: 'Plan managed by your admin',
          body: planManagedByAdminText,
        ),
        const SizedBox(height: 16),
        const _OwnSubscription(),
        AppButton(label: 'Back to Home', onPressed: _home),
      ],
      PlanAccess.admin => [
        const _Message(
          key: ValueKey('plan-status-admin'),
          title: 'You manage the plan',
          body: 'You are a Safe Circle admin, so you can view the plans.',
        ),
        const SizedBox(height: 16),
        AppButton(
          label: 'View plans',
          onPressed: () => context.pushReplacement(RoutePaths.securityPlans),
        ),
      ],
    };

    return PopScope(
      // Reached with go() there is nothing to pop: Back goes Home.
      canPop: context.canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _home();
      },
      child: AppScaffold(
        title: 'Your plan',
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            ...content,
            if (awaitingPayment && access != PlanAccess.admin) ...[
              const SizedBox(height: 24),
              const AppNotice(
                key: ValueKey('plan-status-payment-awaiting'),
                icon: Icons.hourglass_top_rounded,
                message:
                    'A payment you started is still being confirmed. Please '
                    'check its status before doing anything else.',
              ),
              const SizedBox(height: 12),
              AppButton(
                label: 'Check payment status',
                variant: AppButtonVariant.outlined,
                onPressed: () => context.push(RoutePaths.securityPayment),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({super.key, required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 8),
      Text(title, style: AppTextStyles.titleLarge),
      const SizedBox(height: 8),
      Text(body, style: AppTextStyles.bodyMedium.copyWith(height: 1.4)),
    ],
  );
}

/// The signed-in user's own subscription, read-only: plan name, active or
/// expired, and the validity date — each only when the backend sent it.
/// Nothing when there is no record (or it is still loading).
class _OwnSubscription extends ConsumerWidget {
  const _OwnSubscription();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(authSessionProvider.select((s) => s.user?.id));
    final record = ref.watch(subscriptionStatusProvider).value;
    final UserSubscription? subscription = record?.userId == userId
        ? record
        : null;
    if (userId == null || subscription == null) return const SizedBox.shrink();
    final active = isPlanActive(
      userId,
      subscription,
      ref.read(subscriptionClockProvider)(),
    );
    final expiresAt = subscription.expiresAt;
    final name = subscription.planName;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: AppCard(
        key: const ValueKey('plan-status-own-subscription'),
        tone: active ? AppCardTone.success : AppCardTone.surface,
        radius: 18,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              active ? 'Your plan is active' : 'Your plan has expired',
              style: AppTextStyles.titleMedium,
            ),
            if (name != null && name.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(name, style: AppTextStyles.bodyMedium),
            ],
            if (active && expiresAt != null) ...[
              const SizedBox(height: 4),
              Text(
                'Valid until ${formatSubscriptionDate(expiresAt)}',
                style: AppTextStyles.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
