import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon_badge.dart';

/// Single tile in Home's Quick Actions section (Special Ring, Lost Phone,
/// Call, WhatsApp). Feature-scoped — not yet proven reusable outside Home.
///
/// Modeled on the website's feature-card grid: a white card with a
/// tinted icon container, a bold title and short supporting text. Each tile
/// gets its own semantic accent ([iconBackground]/[iconColor]) so the four
/// don't read as identical boxes. [prominent] gives Special Ring/Lost
/// Phone a slightly larger, higher-emphasis treatment than Call/WhatsApp.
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

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: 22,
      onTap: onTap,
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: prominent ? 16 : 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIconBadge(
            icon: icon,
            size: prominent ? AppIconBadgeSize.medium : AppIconBadgeSize.small,
            background: iconBackground,
            foreground: iconColor,
          ),
          SizedBox(height: prominent ? 14 : 10),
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
        ],
      ),
    );
  }
}
