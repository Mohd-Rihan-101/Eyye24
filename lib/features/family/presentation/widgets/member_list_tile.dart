import 'package:flutter/material.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../domain/family_member.dart';

/// Roster row for a [FamilyMember] on the Family Dashboard.
///
/// Shows only what the backend returned: name, relationship, permission, an
/// Owner mark when `is_owner` is true, and the status when it isn't
/// `active`. The mobile number is deliberately not shown here.
class MemberListTile extends StatelessWidget {
  const MemberListTile({
    super.key,
    required this.member,
    required this.onTap,
    this.isDemo = false,
  });

  final FamilyMember member;
  final VoidCallback onTap;

  /// An on-device demo member, not one the backend returned — marked so it
  /// is never mistaken for a real member.
  final bool isDemo;

  @override
  Widget build(BuildContext context) {
    final relationship = member.relationshipLabel;
    final permission = member.permissionLabel;
    final status = member.statusLabel;

    return Semantics(
      button: true,
      child: AppCard(
        padding: const EdgeInsets.all(14),
        onTap: onTap,
        child: Row(
          children: [
            MemberAvatar(member: member),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    member.isCurrentUser
                        ? '${member.displayName} (You)'
                        : member.displayName,
                    style: AppTextStyles.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (relationship != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      relationship,
                      style: AppTextStyles.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  if (member.isOwner ||
                      isDemo ||
                      permission != null ||
                      (status != null && !member.isActive)) ...[
                    const SizedBox(height: 8),
                    // Wraps instead of overflowing at large text sizes.
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (isDemo)
                          const _Pill(
                            label: 'Demo',
                            icon: Icons.science_outlined,
                            background: AppColors.warningSoft,
                            foreground: AppColors.warning,
                          ),
                        if (member.isOwner)
                          const _Pill(
                            label: 'Owner',
                            icon: Icons.star_rounded,
                            background: AppColors.cream,
                            foreground: AppColors.warning,
                          ),
                        if (permission != null)
                          _Pill(
                            label: permission,
                            background: AppColors.primaryLight,
                            foreground: AppColors.primaryDark,
                          ),
                        if (status != null && !member.isActive)
                          _Pill(
                            label: status,
                            background: AppColors.surfaceAlt,
                            foreground: AppColors.textSecondary,
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            const ExcludeSemantics(
              child: Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The member's profile photo when the backend gave a usable URL; otherwise
/// (or if it fails to load) their initial on a soft brand tint.
class MemberAvatar extends StatelessWidget {
  const MemberAvatar({super.key, required this.member, this.size = 48});

  final FamilyMember member;
  final double size;

  @override
  Widget build(BuildContext context) {
    final hasName = member.displayName != FamilyMember.unnamed;
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.primaryLight,
      ),
      child: hasName
          ? Text(
              member.displayName.characters.first.toUpperCase(),
              // Fixed size: it must stay inside the circle.
              textScaler: TextScaler.noScaling,
              style: AppTextStyles.titleLarge.copyWith(
                fontSize: size * 0.4,
                color: AppColors.primaryDark,
              ),
            )
          : Icon(
              Icons.person_rounded,
              size: size * 0.5,
              color: AppColors.primaryDark,
            ),
    );

    final photoUrl = member.profilePhotoUrl;
    return ExcludeSemantics(
      child: photoUrl == null
          ? fallback
          : ClipOval(
              child: Image.network(
                photoUrl,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
                loadingBuilder: (_, child, progress) =>
                    progress == null ? child : fallback,
              ),
            ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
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
