import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Standard sizes so icons carry a consistent visual weight everywhere.
enum AppIconBadgeSize {
  small(container: 36, icon: 18),
  medium(container: 44, icon: 22),
  large(container: 56, icon: 28),
  xlarge(container: 72, icon: 34);

  const AppIconBadgeSize({required this.container, required this.icon});
  final double container;
  final double icon;
}

/// A rounded icon inside a soft circular container — the app's single icon
/// treatment (Material rounded icons, one weight, subtle tinted container).
///
/// Pick the container/foreground pair from the semantic palette rather than
/// inventing colors, e.g. brand red on [AppColors.primaryLight], success
/// green on [AppColors.successSoft], navy on a navy tint.
class AppIconBadge extends StatelessWidget {
  const AppIconBadge({
    super.key,
    required this.icon,
    this.size = AppIconBadgeSize.medium,
    this.background = AppColors.primaryLight,
    this.foreground = AppColors.primary,
    this.gradient,
  });

  final IconData icon;
  final AppIconBadgeSize size;
  final Color background;
  final Color foreground;

  /// Optional gradient fill (overrides [background]) for brand emphasis.
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size.container,
      height: size.container,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: gradient == null ? background : null,
        gradient: gradient,
      ),
      child: Icon(icon, size: size.icon, color: foreground),
    );
  }
}
