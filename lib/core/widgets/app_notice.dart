import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import 'app_card.dart';

/// Compact tinted strip for an inline note or status line (icon + text).
///
/// The icon color follows [tone] so a notice never needs its own palette:
/// cream/warning read as "heads up", success as confirmation, blush as a
/// brand-accented active state.
class AppNotice extends StatelessWidget {
  const AppNotice({
    super.key,
    required this.message,
    this.icon = Icons.info_outline_rounded,
    this.tone = AppCardTone.cream,
    this.leading,
  });

  final String message;
  final IconData icon;
  final AppCardTone tone;

  /// Replaces the default [icon] (e.g. an animated indicator).
  final Widget? leading;

  Color get _iconColor => switch (tone) {
    AppCardTone.cream || AppCardTone.warning => AppColors.warning,
    AppCardTone.success => AppColors.success,
    AppCardTone.blush => AppColors.primary,
    AppCardTone.surface => AppColors.textSecondary,
    AppCardTone.navy => AppColors.textOnDark,
  };

  @override
  Widget build(BuildContext context) {
    return AppCard(
      tone: tone,
      radius: 18,
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          leading ?? Icon(icon, size: 20, color: _iconColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: AppTextStyles.bodySmall.copyWith(
                height: 1.45,
                color: tone == AppCardTone.navy
                    ? AppColors.textOnDark
                    : AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
