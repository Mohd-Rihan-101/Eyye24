import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Decorative primitives borrowed from the eyye24.com website's visual
/// language — big gradient circles, outlined rings and dotted patterns —
/// drawn with plain shapes so no image asset is needed.
///
/// All are purely decorative: wrapped in [ExcludeSemantics] and
/// [IgnorePointer] so they never affect accessibility or hit-testing.

/// A solid circle, optionally filled with a gradient (defaults to the
/// website's magenta→coral [AppColors.brandGradientDiagonal]).
class BrandOrb extends StatelessWidget {
  const BrandOrb({
    super.key,
    required this.size,
    this.gradient = AppColors.brandGradientDiagonal,
    this.color,
  });

  final double size;
  final Gradient? gradient;

  /// When set, a flat [color] is used instead of [gradient].
  final Color? color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          gradient: color == null ? gradient : null,
        ),
      ),
    ),
  );
}

/// An outlined circle (a "ring").
class BrandRing extends StatelessWidget {
  const BrandRing({
    super.key,
    required this.size,
    required this.color,
    this.strokeWidth = 2,
  });

  final double size;
  final Color color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: color, width: strokeWidth),
        ),
      ),
    ),
  );
}

/// A regular grid of small dots — the website's dotted-pattern motif.
class BrandDotGrid extends StatelessWidget {
  const BrandDotGrid({
    super.key,
    this.rows = 4,
    this.columns = 6,
    this.spacing = 11,
    this.dotSize = 3,
    this.color = AppColors.accentPink,
  });

  final int rows;
  final int columns;
  final double spacing;
  final double dotSize;
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: CustomPaint(
        size: Size(
          (columns - 1) * spacing + dotSize,
          (rows - 1) * spacing + dotSize,
        ),
        painter: _DotGridPainter(
          rows: rows,
          columns: columns,
          spacing: spacing,
          dotSize: dotSize,
          color: color,
        ),
      ),
    ),
  );
}

class _DotGridPainter extends CustomPainter {
  const _DotGridPainter({
    required this.rows,
    required this.columns,
    required this.spacing,
    required this.dotSize,
    required this.color,
  });

  final int rows;
  final int columns;
  final double spacing;
  final double dotSize;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final r = dotSize / 2;
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < columns; x++) {
        canvas.drawCircle(Offset(r + x * spacing, r + y * spacing), r, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DotGridPainter old) =>
      old.rows != rows ||
      old.columns != columns ||
      old.spacing != spacing ||
      old.dotSize != dotSize ||
      old.color != color;
}
