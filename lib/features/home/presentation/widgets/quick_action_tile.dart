import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';

/// Single tile in Home's Quick Actions section (Lost Phone, Call,
/// WhatsApp). Feature-scoped — not yet proven reusable outside Home.
///
/// Modeled on the website's feature-card grid: a white card with a
/// tinted icon container, a bold title and short supporting text. Each tile
/// gets its own semantic accent ([iconBackground]/[iconColor]) so they
/// don't read as identical boxes. [prominent] is the full-width Lost Phone
/// tile: a row (larger icon, text, chevron) instead of the stacked layout
/// of the half-width Call/WhatsApp tiles, at least [wideMinHeight] tall so
/// it matches them; it grows with large text instead of clipping.
/// [onTap] opens the action's own screen.
class QuickActionTile extends StatelessWidget {
  const QuickActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.iconBackground,
    required this.iconColor,
    required this.onTap,
    this.prominent = false,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final Color iconBackground;
  final Color iconColor;
  final VoidCallback onTap;
  final bool prominent;

  /// Minimum height of the wide (prominent) tile, padding included: the
  /// height of a Call/WhatsApp tile at normal text size.
  static const double wideMinHeight = 112;

  static const double _wideVerticalPadding = 16;

  @override
  Widget build(BuildContext context) {
    final badge = AppIconBadge(
      icon: icon,
      size: prominent ? AppIconBadgeSize.large : AppIconBadgeSize.small,
      background: iconBackground,
      foreground: iconColor,
    );
    final texts = <Widget>[
      Text(
        label,
        style: AppTextStyles.titleMedium.copyWith(
          fontSize: prominent ? 15.5 : 14.5,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      const SizedBox(height: 2),
      Text(
        subtitle,
        style: AppTextStyles.bodySmall.copyWith(
          fontSize: 12,
          color: AppColors.textSecondary,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ];
    return AppCard(
      radius: 22,
      onTap: onTap,
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: prominent ? _wideVerticalPadding : 14),
      child: prominent
          ? ConstrainedBox(
              // A minimum, not a fixed height: large text can grow it.
              constraints: const BoxConstraints(
                minHeight: wideMinHeight - 2 * _wideVerticalPadding,
              ),
              child: Row(
                children: [
                  badge,
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: texts,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [badge, const SizedBox(height: 10), ...texts],
            ),
    );
  }
}
