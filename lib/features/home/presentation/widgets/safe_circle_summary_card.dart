import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_badge.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_error_view.dart';
import '../../../../core/widgets/app_icon_badge.dart';
import '../../../../core/widgets/app_loader.dart';
import '../../../../core/widgets/brand_decor.dart';
import '../../../family/domain/family_group.dart';

/// Home's "Your Safe Circle" section: a compact summary of the real
/// [FamilyGroup] from [familyProvider] when one exists, or a polished
/// honest empty state when it doesn't. Never shows invented members. While
/// the family list is loading or failed to load it says so instead — the
/// empty state is only for a confirmed empty list.
class SafeCircleSummaryCard extends StatelessWidget {
  const SafeCircleSummaryCard({
    super.key,
    required this.group,
    required this.onViewAll,
    required this.onCreate,
    this.onJoin,
    this.isLoading = false,
    this.errorMessage,
    this.demoMemberCount = 0,
    this.onRetry,
  });

  final FamilyGroup? group;

  /// On-device demo members of [group], shown next to (never added into)
  /// the backend's member count.
  final int demoMemberCount;

  /// The family list hasn't arrived yet.
  final bool isLoading;

  /// Set when the family list failed to load; shown with [onRetry].
  final String? errorMessage;
  final VoidCallback? onRetry;
  final VoidCallback onViewAll;
  final VoidCallback onCreate;

  /// Only shown when non-null — callers only pass this when a real "join"
  /// route already exists.
  final VoidCallback? onJoin;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Your Safe Circle',
                style: AppTextStyles.titleLarge,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (group != null)
              TextButton(
                onPressed: onViewAll,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(44, 32),
                ),
                child: const Text('View all'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (group != null)
          _GroupTile(
            group: group!,
            demoMemberCount: demoMemberCount,
            onTap: onViewAll,
          )
        else if (isLoading)
          const AppCard(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: AppLoader(),
          )
        else if (errorMessage != null)
          AppCard(
            child: AppErrorView(message: errorMessage!, onRetry: onRetry),
          )
        else
          _EmptyState(onCreate: onCreate, onJoin: onJoin),
      ],
    );
  }
}

class _GroupTile extends StatelessWidget {
  const _GroupTile({
    required this.group,
    required this.onTap,
    this.demoMemberCount = 0,
  });

  final int demoMemberCount;

  final FamilyGroup group;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final memberCount = group.membersCount;
    final typeLabel = group.typeLabel;
    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          const AppIconBadge(icon: Icons.groups_rounded),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  group.name,
                  style: AppTextStyles.titleMedium,
                  overflow: TextOverflow.ellipsis,
                ),
                if (memberCount != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    '$memberCount member${memberCount == 1 ? '' : 's'}'
                    '${demoMemberCount == 0 ? '' : ' + $demoMemberCount demo'}',
                    style: AppTextStyles.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          if (typeLabel != null) ...[
            const SizedBox(width: 8),
            AppBadge(label: typeLabel),
          ],
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right_rounded, color: AppColors.textPrimary),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onCreate, this.onJoin});

  final VoidCallback onCreate;
  final VoidCallback? onJoin;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: 28,
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      child: Column(
        children: [
          const _CircleIllustration(),
          const SizedBox(height: 18),
          Text(
            'Build your Safe Circle',
            textAlign: TextAlign.center,
            style: AppTextStyles.titleLarge.copyWith(fontSize: 19),
          ),
          const SizedBox(height: 6),
          Text(
            'Add the people you trust so they can stay connected with you.',
            textAlign: TextAlign.center,
            style: AppTextStyles.bodySmall.copyWith(fontSize: 14),
          ),
          const SizedBox(height: 20),
          AppButton(label: 'Create Safe Circle', onPressed: onCreate),
          if (onJoin != null) ...[
            const SizedBox(height: 10),
            AppButton(
              label: 'Join a Circle',
              onPressed: onJoin,
              variant: AppButtonVariant.outlined,
            ),
          ],
        ],
      ),
    );
  }
}

/// Website-style composition: soft tinted disc, ring, the group icon, and a
/// few small accent dots — built from plain shapes, no image asset.
class _CircleIllustration extends StatelessWidget {
  const _CircleIllustration();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 168,
      height: 112,
      child: Stack(
        alignment: Alignment.center,
        children: [
          const BrandOrb(size: 108, color: AppColors.primarySoft),
          const BrandRing(size: 92, color: AppColors.primaryLight),
          const AppIconBadge(
            icon: Icons.groups_rounded,
            size: AppIconBadgeSize.xlarge,
            gradient: AppColors.brandGradientDiagonal,
            foreground: Colors.white,
          ),
          const Positioned(
            top: 4,
            right: 22,
            child: BrandOrb(size: 14, color: AppColors.accentYellow),
          ),
          const Positioned(
            bottom: 10,
            right: 30,
            child: BrandOrb(size: 8, color: AppColors.accentCoral),
          ),
          Positioned(
            left: 0,
            bottom: 6,
            child: BrandDotGrid(
              rows: 3,
              columns: 4,
              spacing: 9,
              dotSize: 3,
              color: AppColors.accentPink.withValues(alpha: 0.4),
            ),
          ),
        ],
      ),
    );
  }
}
