import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/router/route_paths.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../../family/domain/family_group.dart';
import '../../../family/domain/family_member.dart';
import '../../../family/presentation/providers/family_controller.dart';
import '../../../family/presentation/providers/family_state.dart';
import '../../data/local_subscription_repository.dart';
import '../../data/payment_providers.dart';
import '../../data/pending_payment_store.dart';
import '../../domain/user_subscription.dart';
import 'plan_purchase_controller.dart';
import 'subscription_status_provider.dart';

/// Whether the signed-in user may see the plan purchase UI.
enum PlanAccess {
  /// The Safe Circle list has not arrived yet: show a neutral loader, never
  /// the plans.
  loading,

  /// The first Safe Circle list could not be loaded: fail closed and offer
  /// Retry.
  error,

  /// The user is in no Safe Circle.
  noCircle,

  /// In at least one Safe Circle, but Owner/Admin of none.
  member,

  /// Owner, or `admin` permission, in at least one Safe Circle.
  admin,
}

/// Fixed text for a user who may not manage the plan. No payment wording.
const String planManagedByAdminText =
    'Your Safe Circle admin manages the plan.';

/// The plan-admin rule for one circle, from `GET /families` exactly as the
/// backend sent it: `is_owner: true`, or `my_permission` = `admin`. A
/// missing or unknown value is NOT admin (fail closed). `owner_id` is not
/// used: it has been seen to disagree with `is_owner`.
bool isPlanAdminOf(FamilyGroup group) =>
    group.isOwner == true ||
    PermissionLevel.fromApiValue(group.myPermission) == PermissionLevel.admin;

/// [PlanAccess] for a [FamilyState]. A failed refresh keeps the last list
/// (and so the last known role); only a failed FIRST load is [error].
PlanAccess planAccessFrom(FamilyState family) => switch (family.listStatus) {
  FamilyListStatus.initial || FamilyListStatus.loading => PlanAccess.loading,
  FamilyListStatus.error => PlanAccess.error,
  FamilyListStatus.loaded when family.groups.isEmpty => PlanAccess.noCircle,
  FamilyListStatus.loaded when family.groups.any(isPlanAdminOf) =>
    PlanAccess.admin,
  FamilyListStatus.loaded => PlanAccess.member,
};

/// The single source of truth for "may this user see or start a plan
/// purchase". Derived from [familyProvider] (`GET /families`, which carries
/// `is_owner` / `my_permission` for every circle): no extra request.
///
/// This only hides UI. The backend must also refuse `create-order` for
/// non-admins (see docs/PLAN_ADMIN_ONLY_AUDIT.md).
final planAccessProvider = Provider<PlanAccess>(
  (ref) => planAccessFrom(ref.watch(familyProvider)),
);

/// Route guard for the plan and payment routes: null to allow [location],
/// else [RoutePaths.securityPlanStatus].
///
///  * Choose Plan: admins only.
///  * Payment: admins, and — so an interrupted payment can always be
///    recovered whatever the role — anyone with a payment in progress,
///    awaiting confirmation, or a stored order the backend still has to
///    settle ([paymentInFlight]). Pay Now itself stays guarded in
///    `PlanPurchaseController.purchase`.
///  * Payment success: admins, and anyone whose plan is active (the screen
///    only shows the confirmed plan and leads Home).
String? planRouteRedirect({
  required String location,
  required PlanAccess access,
  required bool paymentInFlight,
  required bool hasActivePlan,
}) {
  if (access == PlanAccess.admin) return null;
  final allowed = switch (location) {
    RoutePaths.securityPlans => false,
    RoutePaths.securityPayment => paymentInFlight,
    RoutePaths.securityPaymentConfirmed ||
    RoutePaths.securityDemoPaymentSuccess => hasActivePlan,
    _ => true,
  };
  return allowed ? null : RoutePaths.securityPlanStatus;
}

/// Whether a payment for the signed-in account is already under way: being
/// processed or awaiting the backend, or a stored order that Razorpay
/// reported as paid. Used only to keep recovery reachable.
bool isPaymentInFlight(
  PlanPurchaseState purchase,
  PendingPaymentOrder? pendingOrder,
) =>
    purchase.isProcessing ||
    purchase.isPending ||
    (pendingOrder?.isAwaitingConfirmation ?? false);

/// Whether [subscription] (the loaded record, if any) is active now for
/// [userId]. Unknown is false.
bool isPlanActive(int? userId, UserSubscription? subscription, DateTime now) =>
    userId != null &&
    subscription != null &&
    subscription.isActiveFor(userId, now);

/// [planRouteRedirect] for [location] with the current provider values,
/// for the router's redirect. Reads only what [location] needs.
String? planRouteRedirectFor(Ref ref, String location) {
  if (!planGuardedRoutes.contains(location)) return null;
  final access = ref.read(planAccessProvider);
  if (access == PlanAccess.admin) return null;
  return planRouteRedirect(
    location: location,
    access: access,
    paymentInFlight:
        location == RoutePaths.securityPayment &&
        isPaymentInFlight(
          ref.read(planPurchaseProvider),
          ref.read(pendingPaymentOrderProvider).value,
        ),
    hasActivePlan: isPlanActive(
      ref.read(authSessionProvider).user?.id,
      ref.read(subscriptionStatusProvider).value,
      ref.read(subscriptionClockProvider)(),
    ),
  );
}

/// The routes [planRouteRedirect] guards.
const Set<String> planGuardedRoutes = {
  RoutePaths.securityPlans,
  RoutePaths.securityPayment,
  RoutePaths.securityPaymentConfirmed,
  RoutePaths.securityDemoPaymentSuccess,
};

/// The first settled [PlanAccess] (not [PlanAccess.loading]). After
/// [timeout] it gives [PlanAccess.error], so a caller never waits forever
/// and never treats an unknown role as admin.
Future<PlanAccess> resolvePlanAccess(
  Ref ref, {
  Duration timeout = const Duration(seconds: 15),
}) {
  final current = ref.read(planAccessProvider);
  if (current != PlanAccess.loading) return Future.value(current);
  final completer = Completer<PlanAccess>();
  late final ProviderSubscription<PlanAccess> subscription;
  final timer = Timer(timeout, () {
    if (!completer.isCompleted) completer.complete(PlanAccess.error);
  });
  subscription = ref.listen<PlanAccess>(planAccessProvider, (_, next) {
    if (next != PlanAccess.loading && !completer.isCompleted) {
      completer.complete(next);
    }
  });
  return completer.future.whenComplete(() {
    timer.cancel();
    subscription.close();
  });
}
