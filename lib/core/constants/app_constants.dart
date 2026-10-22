/// App-wide, non-business constants (spacing, radii, durations).
///
/// Do not add business/feature-specific values here — those belong with
/// the feature that owns them.
abstract final class AppConstants {
  static const String appName = 'EYYE24';

  static const double spacingXs = 4;
  static const double spacingSm = 8;
  static const double spacingMd = 16;
  static const double spacingLg = 24;
  static const double spacingXl = 32;

  /// Fields and mid-size controls.
  static const double borderRadius = 16;

  /// Smaller radius for compact elements (chips, badges, OTP digit boxes)
  /// where the general 16px radius would look oversized.
  static const double borderRadiusSmall = 8;

  /// Cards. The website uses very large radii (30–40px); this is the
  /// mobile-scale equivalent.
  static const double radiusCard = 24;

  /// Hero / feature banners.
  static const double radiusHero = 32;

  /// Buttons are pill-shaped on the website (50px radius).
  static const double radiusPill = 999;

  /// Minimum tap-target height for primary buttons.
  static const double buttonHeight = 54;

  static const Duration defaultAnimationDuration = Duration(milliseconds: 250);
}
