import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_notice.dart';
import '../providers/family_controller.dart';
import '../providers/family_state.dart';
import '../utils/family_errors.dart';

/// Shown when the user is unknown to own a circle or not: no create, no
/// "you already have one" — never guessed.
const String ownerUnknownMessage =
    'EYYE24 could not check whether you already have a Safe Circle, so a '
    'new one cannot be created right now.';

/// "You already have a Safe Circle" with a way to the existing one, or —
/// when ownership is unknown — why creating is not offered (with Retry).
/// Every create entry point uses it instead of its Create button.
class OneCircleLimitNotice extends ConsumerWidget {
  const OneCircleLimitNotice({super.key, this.replace = false});

  /// Replace the current screen (a create form) instead of pushing.
  final bool replace;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final family = ref.watch(familyProvider);
    final owned = family.ownedGroup;
    if (family.ownsCircle == true && owned != null) {
      return Column(
        key: const ValueKey('one-circle-limit'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppNotice(
            tone: AppCardTone.surface,
            icon: Icons.verified_user_outlined,
            message: oneCircleLimitMessage,
          ),
          const SizedBox(height: 12),
          AppButton(
            label: 'Open My Safe Circle',
            icon: Icons.groups_rounded,
            onPressed: () => replace
                ? context.pushReplacement(
                    RoutePaths.familyDashboard,
                    extra: owned.id,
                  )
                : context.push(RoutePaths.familyDashboard, extra: owned.id),
          ),
        ],
      );
    }
    return Column(
      key: const ValueKey('one-circle-unknown'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const AppNotice(
          tone: AppCardTone.surface,
          icon: Icons.help_outline_rounded,
          message: ownerUnknownMessage,
        ),
        const SizedBox(height: 12),
        AppButton(
          label: 'Try Again',
          variant: AppButtonVariant.outlined,
          isLoading: family.isListLoading || family.isRefreshing,
          onPressed: ref.read(familyProvider.notifier).loadFamilies,
        ),
      ],
    );
  }
}

/// Whether a create form may be shown: the user is known not to own a
/// circle, or a create is in flight, or the form's screen is already
/// leaving (a confirmed create navigates on; its exit animation must not
/// flash "you already have a Safe Circle").
bool oneCircleFormAllowed(BuildContext context, FamilyState family) {
  if (family.ownsCircle == false || family.isCreatingGroup) return true;
  final route = ModalRoute.of(context);
  return route != null && !route.isCurrent;
}

/// A create form, only once the user is known NOT to own a circle. While
/// the list loads: a spinner. Otherwise [OneCircleLimitNotice].
class OneCircleCreateGate extends ConsumerWidget {
  const OneCircleCreateGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final family = ref.watch(familyProvider);
    if (oneCircleFormAllowed(context, family)) return child;
    if (family.ownsCircle == null &&
        family.listStatus != FamilyListStatus.loaded &&
        family.listStatus != FamilyListStatus.error) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: CircularProgressIndicator(),
        ),
      );
    }
    return const Padding(
      padding: EdgeInsets.all(24),
      child: OneCircleLimitNotice(replace: true),
    );
  }
}
