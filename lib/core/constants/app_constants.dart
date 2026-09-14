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

  static const double borderRadius = 16;

  static const Duration defaultAnimationDuration = Duration(milliseconds: 250);
}
