import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';

/// Title + supporting line with the same gentle fade/slide-in used by the
/// other setup flows (Tracking Mode, Add Family Member).
class SubscriptionHeading extends StatelessWidget {
  const SubscriptionHeading({
    super.key,
    required this.title,
    required this.subtitle,
    this.leading,
  });

  final String title;
  final String subtitle;

  /// Optional icon badge shown above the title.
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - t)),
          child: child,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (leading != null) ...[leading!, const SizedBox(height: 16)],
          Text(
            title,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 14.5,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Single-select option card: soft brand tint + red outline when selected,
/// white with a neutral outline otherwise — the Tracking Mode card style.
class SubscriptionOptionCard extends StatelessWidget {
  const SubscriptionOptionCard({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.leading,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback? onTap;

  /// E.g. an icon badge.
  final Widget? leading;

  /// Shown before the radio dot, e.g. a "Save 15%" badge.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: subtitle == null ? title : '$title, $subtitle',
    excludeSemantics: true,
    child: Material(
      color: selected ? AppColors.primarySoft : AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.borderStrong,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle!,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              const SizedBox(width: 12),
              SubscriptionRadioDot(selected: selected),
            ],
          ),
        ),
      ),
    ),
  );
}

class SubscriptionRadioDot extends StatelessWidget {
  const SubscriptionRadioDot({super.key, required this.selected});
  final bool selected;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 180),
    width: 20,
    height: 20,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(
        color: selected ? AppColors.primary : AppColors.borderStrong,
        width: 2,
      ),
    ),
    child: selected
        ? Center(
            child: Container(
              width: 10,
              height: 10,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.primary,
              ),
            ),
          )
        : null,
  );
}

/// "Label ........ Value" row for plan/payment summaries.
class SummaryRow extends StatelessWidget {
  const SummaryRow({
    super.key,
    required this.label,
    required this.value,
    this.onDark = false,
    this.emphasize = false,
  });

  final String label;
  final String value;

  /// Light text for [AppColors.navy] surfaces.
  final bool onDark;

  /// Larger, bolder value (e.g. the amount).
  final bool emphasize;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: AppTextStyles.bodyMedium.copyWith(
          color: onDark ? AppColors.textOnDarkMuted : AppColors.textSecondary,
        ),
      ),
      const SizedBox(width: 16),
      Expanded(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style:
              (emphasize ? AppTextStyles.titleLarge : AppTextStyles.titleMedium)
                  .copyWith(
                    color: onDark
                        ? AppColors.textOnDark
                        : AppColors.textPrimary,
                  ),
        ),
      ),
    ],
  );
}

/// Inline error line matching the existing form screens.
class SubscriptionErrorText extends StatelessWidget {
  const SubscriptionErrorText(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      message,
      style: const TextStyle(fontSize: 12.5, color: AppColors.error),
    ),
  );
}
