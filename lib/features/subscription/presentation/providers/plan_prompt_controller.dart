import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/router/route_paths.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import 'subscription_status_provider.dart';

/// The OPTIONAL plan prompt: once per app launch, a signed-in account with
/// a complete profile but no active subscription is shown Choose Plan. It
/// can close it (×) and use Home in free mode.
///
/// State = the account ID the prompt was already shown to in this launch,
/// or null. In memory only — never saved — so a fresh launch prompts again
/// if there is still no active plan. It resets whenever the signed-in
/// account changes (logout, another account), so each account is
/// evaluated on its own. Rebuilds, route refreshes, app resume and auth
/// notifications never re-prompt: only [landingRoute] does, and it is
/// called just by Splash, OTP verification and Profile Setup.
class PlanPromptController extends Notifier<int?> {
  @override
  int? build() {
    ref.watch(authSessionProvider.select((s) => s.user?.id));
    return null;
  }

  /// Where a signed-in account with a complete profile lands: Home with an
  /// active plan (or once prompted this launch), otherwise Choose Plan.
  /// Waits for the account's saved subscription, so the choice is made
  /// from a finished check.
  Future<String> landingRoute() async {
    final userId = ref.read(authSessionProvider).user?.id;
    if (userId == null) return RoutePaths.authMobileNumber;
    final active = await hasActiveSubscription(ref);
    if (!ref.mounted) return RoutePaths.home;
    if (active || state == userId) return RoutePaths.home;
    state = userId;
    return RoutePaths.securityPlans;
  }

  /// The user closed Choose Plan: don't prompt again in this launch.
  /// Changes nothing about the subscription itself.
  void dismiss() => state = ref.read(authSessionProvider).user?.id;
}

final planPromptProvider = NotifierProvider<PlanPromptController, int?>(
  PlanPromptController.new,
);
