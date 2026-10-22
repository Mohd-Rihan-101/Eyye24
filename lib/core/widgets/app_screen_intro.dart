import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import 'app_icon_badge.dart';

/// Short "what this screen does" lead-in shown under the app bar of a
/// feature screen: a tinted icon badge beside one or two lines of copy.
class AppScreenIntro extends StatelessWidget {
  const AppScreenIntro({
    super.key,
    required this.icon,
    required this.message,
    this.iconBackground = AppColors.primaryLight,
    this.iconColor = AppColors.primary,
  });

  final IconData icon;
  final String message;
  final Color iconBackground;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        AppIconBadge(
          icon: icon,
          size: AppIconBadgeSize.large,
          background: iconBackground,
          foreground: iconColor,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            message,
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
