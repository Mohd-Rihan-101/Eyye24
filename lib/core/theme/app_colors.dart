import 'package:flutter/material.dart';

/// Centralized EYYE24 color system — the single source of truth for color.
///
/// Derived from the official eyye24.com website (its `style.css` /
/// `color.css`), not from earlier app screenshots:
///
///  * The site's signature is a magenta→coral gradient,
///    `#EF326F → #FE6C4E` ([brandGradient]); its accent is `#F0346E`.
///  * Text is near-black over white; sections use cream `#FFF8E1`,
///    yellow `#FFC329`, and a deep navy (`#121F54`).
///
/// The site's exact pink/coral are too light for white text to be readable
/// (3.9:1 and ~2.9:1), so [primary] is a slightly deeper coral-red that
/// clears WCAG AA (4.55:1) for white button labels. The exact site colors
/// are kept as [accentPink]/[accentCoral] for gradients and decoration.
///
/// Pink is an accent, not the identity: red/coral + white + navy carry the
/// brand, exactly as on the website. Never hardcode a `Color(0x…)` in a
/// screen — add a semantic name here instead.
abstract final class AppColors {
  // -- Brand ---------------------------------------------------------------

  /// EYYE red/coral — primary actions, active states, key highlights.
  static const Color primary = Color(0xFFDE2F4A);

  /// Pressed / high-emphasis variant of [primary].
  static const Color primaryDark = Color(0xFFB01F3A);

  /// Soft tint of [primary] — icon containers, badges, selected fills.
  static const Color primaryLight = Color(0xFFFFE4E9);

  /// Faintest tint of [primary] — selected-row / soft card backgrounds.
  static const Color primarySoft = Color(0xFFFFF1F3);

  /// Website magenta accent (`#EF326F`) — decoration and gradients only.
  static const Color accentPink = Color(0xFFEF326F);

  /// Website coral (`#FE6C4E`) — gradient end / decoration only.
  static const Color accentCoral = Color(0xFFFE6C4E);

  /// Logo "24" yellow (`#FFC329`) — used sparingly.
  static const Color accentYellow = Color(0xFFFFC329);

  /// Website orange accent (`#FF9131`) — used sparingly.
  static const Color accentOrange = Color(0xFFFF9131);

  /// Deep brand navy (website `#121F54`) — dark high-contrast surfaces.
  static const Color navy = Color(0xFF121F54);

  /// Lighter navy for gradients/outlines on [navy] surfaces.
  static const Color navyLight = Color(0xFF2B3A7A);

  /// Soft navy tint — icon containers for navy-accented items.
  static const Color navySoft = Color(0xFFE6E9F7);

  /// Website cream section color (`#FFF8E1`) — warm highlight cards.
  static const Color cream = Color(0xFFFFF8E1);

  /// Kept for existing call sites; equals [navy].
  static const Color secondary = navy;
  static const Color secondaryLight = navyLight;

  // -- Surfaces ------------------------------------------------------------

  static const Color background = Color(0xFFFFFFFF);
  static const Color surface = Color(0xFFFFFFFF);

  /// Neutral off-white for filled areas that must sit on white.
  static const Color surfaceAlt = Color(0xFFF6F6F9);

  /// Warm surface for feature highlight cards (alias of [cream]).
  static const Color surfaceWarm = cream;

  // -- Text ----------------------------------------------------------------

  /// Near-black with a navy tint (site headings are `#000`).
  static const Color textPrimary = Color(0xFF14172B);

  /// Body/supporting copy (6.3:1 on white).
  static const Color textSecondary = Color(0xFF5A5F73);
  static const Color textOnPrimary = Color(0xFFFFFFFF);
  static const Color textOnDark = Color(0xFFFFFFFF);

  /// Softer text on [navy] surfaces.
  static const Color textOnDarkMuted = Color(0xFFC9D0F0);

  // -- Borders / dividers --------------------------------------------------

  static const Color border = Color(0xFFE6E7EE);

  /// Input outlines, unchecked boxes — needs to read against white.
  static const Color borderStrong = Color(0xFFCBCEDA);

  // -- Status --------------------------------------------------------------

  static const Color success = Color(0xFF15803D);
  static const Color successSoft = Color(0xFFE7F6EC);
  static const Color warning = Color(0xFFB45309);
  static const Color warningSoft = Color(0xFFFFF4DB);
  static const Color error = Color(0xFFB3261E);
  static const Color errorSoft = Color(0xFFFDECEA);

  /// PROPOSAL — NOT client-confirmed (see docs/UI_UX_PLAN.md, Section C).
  ///
  /// Reserved for SOS/emergency UI only so it is never confused with an
  /// ordinary primary action: deeper crimson than [primary].
  static const Color sosEmergency = Color(0xFFC1121F);
  static const Color sosEmergencyBackground = Color(0xFFFDECEA);

  // -- Gradients -----------------------------------------------------------

  /// The website's signature gradient (`#EF326F → #FE6C4E`). For hero
  /// accents, selected highlights and brand marks — not for text-bearing
  /// surfaces (white text on the coral end is too low-contrast).
  static const LinearGradient brandGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [accentPink, accentCoral],
  );

  /// Diagonal variant for circular/organic decoration.
  static const LinearGradient brandGradientDiagonal = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accentPink, accentCoral],
  );

  /// SOS action surface — deep red, safe for white text (≥5.5:1).
  static const LinearGradient sosGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFD7263D), Color(0xFFB00E1E)],
  );
}
