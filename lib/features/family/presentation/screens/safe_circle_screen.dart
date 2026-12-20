import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_feature_placeholder.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/brand_decor.dart';
import '../../domain/family_group.dart';
import '../providers/family_controller.dart';
import '../providers/family_state.dart';
import '../widgets/one_circle_limit.dart';

/// Safe Circle List/Home — the real Safe Circle tab.
///
/// Layout is an implementation PROPOSAL based on docs/UI_UX_PLAN.md
/// (Flow 4 — Family/Safe Circle). Not a client-approved design.
///
/// Shows the signed-in user's families exactly as `GET /families` returned
/// them — no sample or locally created entries, nothing filtered or merged
/// (families may share a name; they are told apart by ID). Loading, empty
/// and error are three distinct states: a failed fetch is never shown as
/// "no families". A Pending Invitations entry sits above the list in every
/// state but loading, so an invited user with no family can still reach it.
///
/// Like Home, the tab has no app bar: a branded header scrolls with the
/// content, and the Create action stays pinned above the bottom navigation
/// so it is always reachable.
class SafeCircleScreen extends ConsumerWidget {
  const SafeCircleScreen({super.key});

  static const _padding = EdgeInsets.fromLTRB(20, 16, 20, 24);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(familyProvider);
    final controller = ref.read(familyProvider.notifier);
    void create() => context.push(RoutePaths.familyCreate);

    final Widget content = switch (state.listStatus) {
      FamilyListStatus.initial || FamilyListStatus.loading => ListView(
        padding: _padding,
        children: const [
          _Header(),
          SizedBox(height: AppConstants.spacingLg),
          _LoadingSkeleton(),
        ],
      ),
      FamilyListStatus.error => ListView(
        padding: _padding,
        children: [
          const _Header(),
          const SizedBox(height: AppConstants.spacingLg),
          _ErrorState(
            message:
                state.listError ??
                'Could not load your families. Please try again.',
            onRetry: controller.loadFamilies,
          ),
          const SizedBox(height: AppConstants.spacingLg),
          const _InvitationsEntry(),
        ],
      ),
      FamilyListStatus.loaded => RefreshIndicator(
        onRefresh: controller.loadFamilies,
        child: _EntranceFade(
          child: _FamilyList(
            state: state,
            onCreate: create,
            onRetry: controller.loadFamilies,
          ),
        ),
      ),
    };

    return AppScaffold(
      showAppBar: false,
      body: Column(
        children: [
          Expanded(child: content),
          if (state.listStatus == FamilyListStatus.loaded && state.hasGroup)
            // One Safe Circle per user: only when the user is known not to
            // own one (see the notice at the end of the list otherwise).
            if (state.ownsCircle == false) _CreateBar(onCreate: create),
        ],
      ),
    );
  }
}

/// Fades/slides the loaded content in once. It is not keyed to the data, so
/// rebuilds and refreshes never replay it.
class _EntranceFade extends StatelessWidget {
  const _EntranceFade({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - t)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// Branded header: title, tagline and — once the list is known — how many
/// families the backend returned.
class _Header extends StatelessWidget {
  const _Header({this.familyCount});

  /// Null while the list isn't loaded; the count is never guessed.
  final int? familyCount;

  @override
  Widget build(BuildContext context) {
    final count = familyCount;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppConstants.radiusHero),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primarySoft, AppColors.surface],
        ),
        border: Border.all(color: AppColors.primaryLight),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppConstants.radiusHero),
        child: Stack(
          children: [
            // Decorative cluster (top-right), cropped by the card edge.
            const Positioned(
              top: -62,
              right: -58,
              child: BrandRing(size: 170, color: AppColors.primaryLight),
            ),
            const Positioned(top: -40, right: -36, child: BrandOrb(size: 112)),
            const Positioned(
              top: 12,
              right: 14,
              child: ExcludeSemantics(
                child: Icon(
                  Icons.groups_rounded,
                  size: 32,
                  color: Colors.white,
                ),
              ),
            ),
            const Positioned(
              top: 70,
              right: 84,
              child: BrandOrb(size: 10, color: AppColors.accentYellow),
            ),
            Padding(
              // Right inset keeps the text clear of the gradient orb.
              padding: const EdgeInsets.fromLTRB(20, 22, 88, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: const Text(
                      'Safe Circle',
                      style: AppTextStyles.headlineLarge,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Your family, connected and protected.',
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (count != null && count > 0) ...[
                    const SizedBox(height: 14),
                    _CountPill(count: count),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppConstants.radiusPill),
        border: Border.all(color: AppColors.primaryLight),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.verified_user_rounded,
            size: 14,
            color: AppColors.primary,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '$count family group${count == 1 ? '' : 's'}',
              style: AppTextStyles.labelSmall.copyWith(
                fontSize: 12,
                color: AppColors.primaryDark,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FamilyList extends StatelessWidget {
  const _FamilyList({
    required this.state,
    required this.onCreate,
    required this.onRetry,
  });

  final FamilyState state;
  final VoidCallback onCreate;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final warning = state.refreshWarning;
    final groups = state.groups;
    return ListView(
      // Always scrollable so pull-to-refresh works on a short/empty list.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: SafeCircleScreen._padding,
      children: [
        _Header(familyCount: groups.length),
        const SizedBox(height: AppConstants.spacingLg),
        if (warning != null) ...[
          _RefreshWarning(
            message: warning,
            isRefreshing: state.isRefreshing,
            onRetry: onRetry,
          ),
          const SizedBox(height: AppConstants.spacingLg),
        ],
        const _InvitationsEntry(),
        const SizedBox(height: AppConstants.spacingLg),
        if (groups.isEmpty)
          _EmptyState(onCreate: onCreate)
        else ...[
          Text('Your families', style: AppTextStyles.titleLarge),
          const SizedBox(height: 12),
          // One card per backend family, keyed by ID (names can repeat).
          for (final group in groups)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _FamilyCard(key: ValueKey(group.id), group: group),
            ),
          // One Safe Circle per user: an owner (or a user whose ownership
          // is unknown) gets this instead of the pinned Create action.
          if (state.ownsCircle != false) ...[
            const SizedBox(height: 12),
            const OneCircleLimitNotice(),
          ],
        ],
      ],
    );
  }
}

/// Opens Pending Invitations, and Join with a code. No invitation count is
/// shown: it would need its own request on every visit to this tab; the
/// screen loads the list itself.
class _InvitationsEntry extends StatelessWidget {
  const _InvitationsEntry();

  @override
  Widget build(BuildContext context) {
    // Side by side, so adding Join didn't push the family list further down.
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _EntryCard(
              icon: Icons.mark_email_unread_outlined,
              title: 'Pending invitations',
              onTap: () => context.push(RoutePaths.familyInvitations),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _EntryCard(
              icon: Icons.vpn_key_outlined,
              title: 'Join with a code',
              onTap: () => context.push(RoutePaths.familyJoin),
            ),
          ),
        ],
      ),
    );
  }
}

class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: AppCard(
        padding: const EdgeInsets.all(12),
        onTap: onTap,
        child: Row(
          children: [
            AppIconBadge(
              icon: icon,
              size: AppIconBadgeSize.small,
              background: AppColors.primarySoft,
              foreground: AppColors.primary,
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: AppTextStyles.titleMedium)),
          ],
        ),
      ),
    );
  }
}

/// Shown above a list that may be out of date because a refresh failed.
class _RefreshWarning extends StatelessWidget {
  const _RefreshWarning({
    required this.message,
    required this.isRefreshing,
    required this.onRetry,
  });

  final String message;
  final bool isRefreshing;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppNotice(message: message, tone: AppCardTone.warning),
        const SizedBox(height: AppConstants.spacingSm),
        AppButton(
          label: 'Refresh list',
          variant: AppButtonVariant.text,
          icon: Icons.refresh_rounded,
          isLoading: isRefreshing,
          onPressed: onRetry,
        ),
      ],
    );
  }
}

/// Soft lift shared by the cards on this screen.
List<BoxShadow> get _cardShadow => [
  BoxShadow(
    color: AppColors.navy.withValues(alpha: 0.06),
    blurRadius: 18,
    offset: const Offset(0, 6),
  ),
];

/// Icon and accent for a family, chosen only from its backend `type` — so a
/// family always looks the same, and nothing is implied beyond the type.
({IconData icon, Color background, Color foreground}) _typeAccent(
  GroupType? type,
) => switch (type) {
  GroupType.home => (
    icon: Icons.home_rounded,
    background: AppColors.primaryLight,
    foreground: AppColors.primary,
  ),
  GroupType.villa => (
    icon: Icons.villa_rounded,
    background: AppColors.warningSoft,
    foreground: AppColors.warning,
  ),
  GroupType.mansion => (
    icon: Icons.castle_rounded,
    background: AppColors.navySoft,
    foreground: AppColors.navy,
  ),
  null => (
    icon: Icons.groups_rounded,
    background: AppColors.surfaceAlt,
    foreground: AppColors.textSecondary,
  ),
};

class _FamilyCard extends StatelessWidget {
  const _FamilyCard({super.key, required this.group});

  final FamilyGroup group;

  @override
  Widget build(BuildContext context) {
    final membersCount = group.membersCount;
    final typeLabel = group.typeLabel;
    final accent = _typeAccent(group.type);

    return Semantics(
      button: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppConstants.radiusCard),
          boxShadow: _cardShadow,
        ),
        child: AppCard(
          padding: const EdgeInsets.all(14),
          onTap: () =>
              context.push(RoutePaths.familyDashboard, extra: group.id),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: accent.background,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(accent.icon, size: 26, color: accent.foreground),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.name,
                      style: AppTextStyles.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (membersCount != null || typeLabel != null) ...[
                      const SizedBox(height: 8),
                      // Wraps instead of overflowing at large text sizes.
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (typeLabel != null)
                            _MetaPill(
                              label: typeLabel,
                              background: accent.background,
                              foreground: accent.foreground,
                            ),
                          // Only shown when the backend sent a count.
                          if (membersCount != null)
                            _MetaPill(
                              icon: Icons.person_rounded,
                              label:
                                  '$membersCount member'
                                  '${membersCount == 1 ? '' : 's'}',
                              background: AppColors.surfaceAlt,
                              foreground: AppColors.textSecondary,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              const ExcludeSemantics(
                child: AppIconBadge(
                  icon: Icons.chevron_right_rounded,
                  size: AppIconBadgeSize.small,
                  background: AppColors.surfaceAlt,
                  foreground: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({
    required this.label,
    required this.background,
    required this.foreground,
    this.icon,
  });

  final String label;
  final Color background;
  final Color foreground;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppConstants.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: foreground),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.labelSmall.copyWith(
                fontSize: 12,
                letterSpacing: 0.2,
                color: foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The primary action, pinned above the bottom navigation so it is always
/// reachable however long the list is.
class _CreateBar extends StatelessWidget {
  const _CreateBar({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppConstants.radiusPill),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.28),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: AppButton(
            label: 'Create Family Group',
            icon: Icons.group_add_rounded,
            onPressed: onCreate,
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: 28,
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppFeaturePlaceholder(
            icon: Icons.groups_outlined,
            title: 'No Safe Circle yet',
            message:
                'Create a family group to start building your Safe '
                'Circle.',
            badgeLabel: null,
          ),
          const SizedBox(height: AppConstants.spacingLg),
          AppButton(
            label: 'Create Family Group',
            icon: Icons.group_add_rounded,
            onPressed: onCreate,
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: 28,
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppIconBadge(
            icon: Icons.cloud_off_rounded,
            size: AppIconBadgeSize.xlarge,
            background: AppColors.errorSoft,
            foreground: AppColors.error,
          ),
          const SizedBox(height: AppConstants.spacingMd),
          Text(
            "We couldn't load your families",
            textAlign: TextAlign.center,
            style: AppTextStyles.titleLarge,
          ),
          const SizedBox(height: AppConstants.spacingSm),
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppConstants.spacingLg),
          AppButton(
            label: 'Retry',
            icon: Icons.refresh_rounded,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}

/// Placeholder card shapes that gently pulse while the first list loads —
/// no text or counts, so nothing can be mistaken for real data.
class _LoadingSkeleton extends StatefulWidget {
  const _LoadingSkeleton();

  @override
  State<_LoadingSkeleton> createState() => _LoadingSkeletonState();
}

class _LoadingSkeletonState extends State<_LoadingSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _pulse.value = 1;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading your families',
      liveRegion: true,
      child: FadeTransition(
        opacity: Tween<double>(begin: 0.45, end: 1).animate(_pulse),
        child: Column(
          children: [
            for (var i = 0; i < 4; i++)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: _SkeletonCard(),
              ),
          ],
        ),
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  static Widget _bar(double width, double height) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: AppColors.surfaceAlt,
      borderRadius: BorderRadius.circular(AppConstants.radiusPill),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _bar(150, 14),
                  const SizedBox(height: 10),
                  _bar(90, 12),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
