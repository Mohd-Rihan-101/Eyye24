import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Centralized EYYE24 typography.
///
/// One family everywhere — **Epilogue**, the eyye24.com website typeface,
/// bundled in `assets/fonts` (weights 400/500/600/700/800). Never mix in a
/// second family. Headings are heavy and dark for the same confident feel
/// as the website; body copy stays regular weight and slate-navy, never
/// gray/purple.
///
/// Scale (logical px): hero 30 · screen title 26 · section title 20 ·
/// card title 16 · body 14–16 · supporting 12–13.
abstract final class AppTextStyles {
  static const String fontFamily = 'Epilogue';

  /// Large hero statement ("Your family, safer together.").
  static const TextStyle hero = TextStyle(
    fontFamily: fontFamily,
    fontSize: 30,
    height: 1.15,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.6,
    color: AppColors.textPrimary,
  );

  /// Screen title (auth/onboarding headings, empty-state titles).
  static const TextStyle headlineLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 26,
    height: 1.2,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.4,
    color: AppColors.textPrimary,
  );

  static const TextStyle headlineMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 22,
    height: 1.25,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    color: AppColors.textPrimary,
  );

  /// Section title ("Quick Actions", "Your Safe Circle").
  static const TextStyle titleLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 20,
    height: 1.25,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    color: AppColors.textPrimary,
  );

  /// Card title.
  static const TextStyle titleMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 16,
    height: 1.3,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
  );

  static const TextStyle bodyLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 16,
    height: 1.45,
    fontWeight: FontWeight.w400,
    color: AppColors.textPrimary,
  );

  static const TextStyle bodyMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    height: 1.45,
    fontWeight: FontWeight.w400,
    color: AppColors.textPrimary,
  );

  static const TextStyle bodySmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 13,
    height: 1.4,
    fontWeight: FontWeight.w400,
    color: AppColors.textSecondary,
  );

  static const TextStyle buttonText = TextStyle(
    fontFamily: fontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.1,
    color: AppColors.textOnPrimary,
  );

  /// Compact label style for badges/chips (e.g. permission level, plan tier).
  static const TextStyle labelSmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.4,
    color: AppColors.textSecondary,
  );

  /// Large tabular-style numerals for OTP digit boxes and countdowns.
  static const TextStyle numericLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 24,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}
