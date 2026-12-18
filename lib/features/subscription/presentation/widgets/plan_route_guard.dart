import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../family/presentation/providers/family_controller.dart';
import '../../../family/presentation/providers/family_state.dart';
import '../../data/local_subscription_repository.dart';
import '../../data/payment_providers.dart';
import '../providers/plan_access_provider.dart';
import '../providers/plan_purchase_controller.dart';
import '../providers/subscription_status_provider.dart';

/// Keeps a plan or payment screen ([location], one of [planGuardedRoutes])
/// admin-only WHILE it is open. The router's redirect covers arriving
/// there (deep link, push, back stack); this covers the role changing
/// afterwards (another admin changes it, ownership is transferred, a
/// refresh says so).
///
/// When [planRouteRedirect] no longer allows [location], [child] is
/// replaced by a neutral loader (never the plans or payment UI) and, once
/// this route is the visible one, the user is sent to Plan Status. A
/// payment in progress or awaiting confirmation keeps Payment open, so the
/// user can always finish or recover it.
///
/// Choose Plan also refreshes the Safe Circle list when it opens (one
/// shared `GET /families`), so a role changed elsewhere is noticed.
class PlanRouteGuard extends ConsumerStatefulWidget {
  const PlanRouteGuard({
    super.key,
    required this.location,
    required this.child,
  });

  final String location;
  final Widget child;

  @override
  ConsumerState<PlanRouteGuard> createState() => _PlanRouteGuardState();
}

class _PlanRouteGuardState extends ConsumerState<PlanRouteGuard> {
  GoRouter? _router;
  bool _redirectScheduled = false;

  @override
  void initState() {
    super.initState();
    if (widget.location == RoutePaths.securityPlans) {
      Future.microtask(() {
        if (!mounted) return;
        final family = ref.read(familyProvider);
        if (family.listStatus == FamilyListStatus.loaded) {
          ref.read(familyProvider.notifier).loadFamilies();
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context);
    if (!identical(router, _router)) {
      _router?.routerDelegate.removeListener(_onRouteChanged);
      _router = router?..routerDelegate.addListener(_onRouteChanged);
    }
  }

  @override
  void dispose() {
    _router?.routerDelegate.removeListener(_onRouteChanged);
    super.dispose();
  }

  /// A screen above this one was closed: re-check, as this one may now be
  /// visible again.
  void _onRouteChanged() {
    if (mounted) setState(() {});
  }

  /// Whether this route is the top-most page (pushed pages included; the
  /// configuration's `uri` would still name the page underneath).
  bool get _isVisibleRoute {
    final matches = _router?.routerDelegate.currentConfiguration;
    if (matches == null || matches.isEmpty) return false;
    return matches.last.matchedLocation == widget.location;
  }

  void _scheduleRedirect(String target) {
    if (_redirectScheduled) return;
    _redirectScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _redirectScheduled = false;
      // Only the visible route moves the user: a guarded screen under
      // Payment must not end a checkout that is still allowed.
      if (!mounted || !_isVisibleRoute) return;
      context.go(target);
    });
  }

  @override
  Widget build(BuildContext context) {
    final location = widget.location;
    final access = ref.watch(planAccessProvider);
    final String? target;
    if (access == PlanAccess.admin) {
      target = null;
    } else {
      final isPayment = location == RoutePaths.securityPayment;
      final isSuccess =
          location == RoutePaths.securityPaymentConfirmed ||
          location == RoutePaths.securityDemoPaymentSuccess;
      target = planRouteRedirect(
        location: location,
        access: access,
        paymentInFlight:
            isPayment &&
            isPaymentInFlight(
              ref.watch(planPurchaseProvider),
              ref.watch(pendingPaymentOrderProvider).value,
            ),
        hasActivePlan:
            isSuccess &&
            isPlanActive(
              ref.watch(authSessionProvider.select((s) => s.user?.id)),
              ref.watch(subscriptionStatusProvider).value,
              ref.read(subscriptionClockProvider)(),
            ),
      );
    }
    if (target == null) return widget.child;
    _scheduleRedirect(target);
    return const Scaffold(
      key: ValueKey('plan-route-guard-blocked'),
      body: Center(child: AppLoader()),
    );
  }
}
