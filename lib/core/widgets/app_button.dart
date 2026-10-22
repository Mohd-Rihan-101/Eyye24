import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// Visual variant for [AppButton] — a clear three-level hierarchy plus two
/// semantic variants.
///
///  * [primary]     — the one main action on a screen (solid red/coral).
///  * [outlined]    — secondary action (white with a red/coral outline).
///  * [text]        — tertiary/low-emphasis action (red/coral text only).
///  * [destructive] — irreversible/harmful actions (e.g. Leave Group, Log
///    Out): deep error red.
///  * [emergency]   — SOS-related actions only. Uses
///    [AppColors.sosEmergency], a PROPOSAL color pending client
///    confirmation (see docs/UI_UX_PLAN.md, Section C).
///
/// All buttons are pill-shaped to match the eyye24.com website. Shape,
/// height and typography come from the global theme (`AppTheme`).
enum AppButtonVariant { primary, outlined, text, destructive, emergency }

/// Standard full-width action button following the app theme.
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    this.variant = AppButtonVariant.primary,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final AppButtonVariant variant;

  /// Optional leading icon.
  final IconData? icon;

  bool get _onFilledSurface =>
      variant == AppButtonVariant.primary ||
      variant == AppButtonVariant.destructive ||
      variant == AppButtonVariant.emergency;

  @override
  Widget build(BuildContext context) {
    final child = isLoading
        ? SizedBox(
            height: 20,
            width: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: _onFilledSurface
                  ? AppColors.textOnPrimary
                  : AppColors.primary,
            ),
          )
        : icon == null
        ? Text(label, textAlign: TextAlign.center)
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 8),
              Flexible(child: Text(label, textAlign: TextAlign.center)),
            ],
          );

    final effectiveOnPressed = isLoading ? null : onPressed;

    // While loading, keep the button at full strength instead of the faded
    // disabled look, so the spinner stays clearly visible.
    ButtonStyle? filled(Color color) => ElevatedButton.styleFrom(
      backgroundColor: color,
      foregroundColor: AppColors.textOnPrimary,
      disabledBackgroundColor: isLoading ? color : color.withValues(alpha: 0.4),
      disabledForegroundColor: AppColors.textOnPrimary,
      textStyle: AppTextStyles.buttonText,
    );

    return SizedBox(
      width: double.infinity,
      child: switch (variant) {
        AppButtonVariant.primary => ElevatedButton(
          style: filled(AppColors.primary),
          onPressed: effectiveOnPressed,
          child: child,
        ),
        AppButtonVariant.outlined => OutlinedButton(
          onPressed: effectiveOnPressed,
          child: child,
        ),
        AppButtonVariant.text => TextButton(
          onPressed: effectiveOnPressed,
          child: child,
        ),
        AppButtonVariant.destructive => ElevatedButton(
          style: filled(AppColors.error),
          onPressed: effectiveOnPressed,
          child: child,
        ),
        AppButtonVariant.emergency => ElevatedButton(
          style: filled(AppColors.sosEmergency),
          onPressed: effectiveOnPressed,
          child: child,
        ),
      },
    );
  }
}
