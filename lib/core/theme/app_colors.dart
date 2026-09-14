import 'package:flutter/material.dart';

/// Centralized color palette for EYYE24.
///
/// These values are an initial approximation of the EYYE24 brand identity
/// (white background, pink/magenta accent, dark navy secondary). They are
/// intentionally kept in one place so they can be swapped once the final
/// Figma/UI kit is approved by the client.
abstract final class AppColors {
  // Brand
  static const Color primary = Color(0xFFE6007E);
  static const Color primaryDark = Color(0xFFB8005F);
  static const Color primaryLight = Color(0xFFF9C9E2);

  static const Color secondary = Color(0xFF1B1F3B);
  static const Color secondaryLight = Color(0xFF3A3F63);

  // Surfaces
  static const Color background = Color(0xFFFFFFFF);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceAlt = Color(0xFFFBF0F6);

  // Text
  static const Color textPrimary = Color(0xFF1B1F3B);
  static const Color textSecondary = Color(0xFF6B6F8A);
  static const Color textOnPrimary = Color(0xFFFFFFFF);

  // Borders / dividers
  static const Color border = Color(0xFFE7E5EF);

  // Status
  static const Color success = Color(0xFF2E9E5B);
  static const Color warning = Color(0xFFE0A020);
  static const Color error = Color(0xFFD32F2F);
}
