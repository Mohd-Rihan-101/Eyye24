import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../domain/screen_time.dart';
import '../utils/screen_time_format.dart';

/// Today's total against the daily limit: a progress ring plus
/// Used / Limit / Remaining figures.
class ScreenTimeSummaryCard extends StatelessWidget {
  const ScreenTimeSummaryCard({
    super.key,
    required this.summary,
    this.usedLabel = 'Used today',
  });

  final ScreenTimeSummary summary;
  final String usedLabel;

  @override
  Widget build(BuildContext context) {
    final over = summary.isOverLimit;
    final statusText = over
        ? 'Over limit by ${formatUsageShort(summary.overBy)}'
        : '${summary.percentUsed}% of daily limit used';

    return AppCard(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
      child: Column(
        children: [
          Semantics(
            label:
                'Total screen time today ${formatUsageLong(summary.totalUsage)}, '
                '${summary.percentUsed} percent of the '
                '${formatUsageLong(summary.dailyLimit)} daily limit',
            excludeSemantics: true,
            child: _UsageRing(summary: summary),
          ),
          const SizedBox(height: 14),
          Container(
            key: const ValueKey('screen-time-status'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: over ? AppColors.errorSoft : AppColors.successSoft,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  over
                      ? Icons.warning_amber_rounded
                      : Icons.check_circle_rounded,
                  size: 16,
                  color: over ? AppColors.error : AppColors.success,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    statusText,
                    style: AppTextStyles.bodySmall.copyWith(
                      fontWeight: FontWeight.w700,
                      color: over ? AppColors.error : AppColors.success,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _Figure(
                  label: usedLabel,
                  value: formatUsageShort(summary.totalUsage),
                ),
              ),
              Expanded(
                child: _Figure(
                  label: 'Daily limit',
                  value: formatUsageShort(summary.dailyLimit),
                ),
              ),
              Expanded(
                child: _Figure(
                  key: const ValueKey('screen-time-remaining'),
                  label: 'Remaining',
                  value: formatUsageShort(summary.remaining),
                  valueColor: over ? AppColors.error : AppColors.success,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _UsageRing extends StatelessWidget {
  const _UsageRing({required this.summary});

  final ScreenTimeSummary summary;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: summary.progress),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => CustomPaint(
        key: const ValueKey('screen-time-ring'),
        painter: _RingPainter(progress: value, over: summary.isOverLimit),
        child: child,
      ),
      child: SizedBox.square(
        dimension: 156,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  formatUsageShort(summary.totalUsage),
                  style: AppTextStyles.headlineLarge,
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'of ${formatUsageShort(summary.dailyLimit)} limit',
                  style: AppTextStyles.bodySmall,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress, required this.over});

  final double progress;
  final bool over;

  static const _stroke = 14.0;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (size.shortestSide - _stroke) / 2,
    );
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke
        ..color = AppColors.surfaceAlt,
    );
    if (progress <= 0) return;
    final sweep = math.pi * 2 * progress;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round;
    if (over) {
      paint.color = AppColors.error;
    } else {
      paint.shader = SweepGradient(
        startAngle: 0,
        endAngle: sweep,
        colors: const [AppColors.accentPink, AppColors.accentCoral],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(rect);
    }
    canvas.drawArc(rect, -math.pi / 2, sweep, false, paint);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.over != over;
}

class _Figure extends StatelessWidget {
  const _Figure({
    super.key,
    required this.label,
    required this.value,
    this.valueColor = AppColors.textPrimary,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: AppTextStyles.titleMedium.copyWith(
              fontSize: 17,
              color: valueColor,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: AppTextStyles.bodySmall.copyWith(fontSize: 12),
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}
