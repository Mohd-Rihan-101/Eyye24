import 'package:flutter/material.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/brand_decor.dart';

/// Auth-only layout: a centered, scrollable column with the EYYE24 logo and
/// subtle website-style decoration. Colors, fields and buttons all come
/// from the global theme — only the roomier field padding is local.
class AuthLayout extends StatelessWidget {
  const AuthLayout({
    super.key,
    required this.children,
    this.compact = false,
    this.showBack = false,
    this.verticalCenter = false,
    this.dense = false,
  });
  final List<Widget> children;

  /// Logo-free, top-aligned, tighter layout (used by Create Profile).
  final bool compact;

  /// Adds an on-screen back arrow.
  final bool showBack;

  /// Vertically centers a compact layout (short screens).
  final bool verticalCenter;

  /// Keeps the logo and decoration but with a smaller logo and tighter gaps, for
  /// content that has to fit above the keyboard.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 18,
          ),
          errorMaxLines: 2,
        ),
      ),
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Stack(
          children: [
            // Decoration lives outside the SafeArea so it bleeds under the
            // status bar instead of being cut flat by it.
            if (!compact) ...[
              Positioned(
                top: -70,
                right: -72,
                child: Opacity(opacity: 0.14, child: const BrandOrb(size: 250)),
              ),
              Positioned(
                // Clears the back arrow, which moves with the status bar.
                top: showBack ? MediaQuery.paddingOf(context).top + 52 : 64,
                left: 24,
                child: Opacity(
                  opacity: 0.5,
                  child: const BrandDotGrid(rows: 3, columns: 4),
                ),
              ),
            ],
            SafeArea(
              child: Stack(
                children: [
                  Align(
                    alignment: compact && !verticalCenter
                        ? Alignment.topCenter
                        : Alignment.center,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: EdgeInsets.fromLTRB(
                          28,
                          compact ? (showBack ? 56 : 16) : (dense ? 12 : 40),
                          28,
                          compact || dense ? 16 : 40,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!compact) ...[
                              Center(
                                child: dense
                                    ? const AuthLogo(width: 148, height: 60)
                                    : const AuthLogo(),
                              ),
                              SizedBox(height: dense ? 20 : 48),
                            ],
                            ...children,
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (showBack)
                    Positioned(
                      top: 4,
                      left: 12,
                      child: IconButton(
                        tooltip: 'Back',
                        icon: const Icon(Icons.arrow_back_rounded),
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AuthLogo extends StatelessWidget {
  const AuthLogo({super.key, this.width = 180, this.height = 72});
  final double width;
  final double height;
  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/images/eyye24_logo.png',
    width: width,
    height: height,
    fit: BoxFit.contain,
    filterQuality: FilterQuality.high,
    semanticLabel: 'EYYE24',
  );
}

class AuthHeading extends StatelessWidget {
  const AuthHeading(this.title, this.subtitle, {super.key});
  final String title;
  final String subtitle;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: AppTextStyles.headlineLarge.copyWith(fontSize: 28)),
      const SizedBox(height: 12),
      Text(
        subtitle,
        style: AppTextStyles.bodyLarge.copyWith(
          fontSize: 15,
          height: 1.5,
          color: AppColors.textSecondary,
        ),
      ),
      const SizedBox(height: 30),
    ],
  );
}

/// Primary auth action: the standard solid red/coral pill button.
///
/// Disabled = faded; loading = full-strength with a spinner.
class AuthButton extends StatelessWidget {
  const AuthButton({
    super.key,
    required this.label,
    this.onPressed,
    this.loading = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: ElevatedButton(
      onPressed: loading ? null : onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.textOnPrimary,
        disabledBackgroundColor: loading
            ? AppColors.primary
            : AppColors.primary.withValues(alpha: 0.4),
        disabledForegroundColor: AppColors.textOnPrimary,
        minimumSize: const Size(0, 56),
      ),
      child: loading
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.textOnPrimary,
                semanticsLabel: 'Loading',
              ),
            )
          : Text(label, textAlign: TextAlign.center),
    ),
  );
}

class AuthOutlinedButton extends StatelessWidget {
  const AuthOutlinedButton({
    super.key,
    required this.label,
    required this.onPressed,
  });
  final String label;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 56)),
      child: Text(label, textAlign: TextAlign.center),
    ),
  );
}

class AuthFieldLabel extends StatelessWidget {
  const AuthFieldLabel(this.text, {super.key, this.optional = false});
  final String text;
  final bool optional;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text.rich(
      TextSpan(
        text: text,
        style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700),
        children: [
          if (optional)
            TextSpan(
              text: '  (Optional)',
              style: AppTextStyles.bodyMedium.copyWith(
                fontWeight: FontWeight.w400,
                color: AppColors.textSecondary,
              ),
            ),
        ],
      ),
    ),
  );
}

class AuthSelectField extends StatelessWidget {
  const AuthSelectField({
    super.key,
    required this.hint,
    required this.value,
    required this.options,
    required this.onChanged,
    this.validator,
    this.errorText,
  });
  final String hint;
  final String? value;
  final List<String> options;
  final ValueChanged<String?> onChanged;
  final String? Function(String?)? validator;

  /// Shown regardless of [validator] (e.g. a submit attempt or a backend
  /// 422 message); null falls back to [validator].
  final String? errorText;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    initialValue: value,
    isExpanded: true,
    borderRadius: BorderRadius.circular(AppConstants.borderRadius),
    icon: const Icon(Icons.keyboard_arrow_down_rounded),
    autovalidateMode: AutovalidateMode.onUserInteraction,
    decoration: InputDecoration(hintText: hint),
    items: options
        .map((o) => DropdownMenuItem(value: o, child: Text(o)))
        .toList(),
    onChanged: onChanged,
    validator: validator,
    forceErrorText: errorText,
  );
}
