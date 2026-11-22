import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../domain/screen_time.dart';
import '../utils/screen_time_format.dart';

/// Weekly bar chart with the daily limit drawn across it. Tapping a bar
/// shows that day's total. A small custom chart — no chart package.
class WeeklyScreenTimeChart extends StatefulWidget {
  const WeeklyScreenTimeChart({
    super.key,
    required this.week,
    required this.dailyLimit,
  });

  final WeeklyScreenTime week;
  final Duration dailyLimit;

  @override
  State<WeeklyScreenTimeChart> createState() => _WeeklyScreenTimeChartState();
}

class _WeeklyScreenTimeChartState extends State<WeeklyScreenTimeChart> {
  late int _selectedWeekday =
      (widget.week.days.where((d) => d.isToday).firstOrNull ??
              widget.week.days.last)
          .weekday;

  static const _plotHeight = 168.0;
  static const _axisWidth = 30.0;
  static const _labelHeight = 26.0;
  static const _topPad = 8.0;

  @override
  Widget build(BuildContext context) {
    final days = widget.week.days;
    final limit = widget.dailyLimit;
    final selected = days.firstWhere(
      (d) => d.weekday == _selectedWeekday,
      orElse: () => days.last,
    );
    final selectedOver = selected.usage > limit;

    final peak = days.map((d) => d.usage).fold(limit, (a, b) => b > a ? b : a);
    final scaleHours = (peak.inMinutes / 60).ceil().clamp(1, 24);
    final scaleMinutes = scaleHours * 60;
    double yFor(int minutes) =>
        _topPad + _plotHeight - minutes / scaleMinutes * _plotHeight;

    return AppCard(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(14, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Selected-day readout.
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      selected.isToday
                          ? '${selected.dayName} (today)'
                          : selected.dayName,
                      key: const ValueKey('weekly-selected-day'),
                      style: AppTextStyles.bodySmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      selected.hasData
                          ? formatUsageShort(selected.usage)
                          : 'No data',
                      key: const ValueKey('weekly-selected-usage'),
                      style: AppTextStyles.headlineMedium,
                    ),
                  ],
                ),
              ),
              Flexible(
                child: Text(
                  switch (selected.coverage) {
                    DayCoverage.none =>
                      'Android no longer has usage history for this day',
                    DayCoverage.partial =>
                      'Partial day — history starts part-way through',
                    DayCoverage.complete =>
                      selectedOver
                          ? '${formatUsageShort(selected.usage - limit)} over limit'
                          : 'Within limit',
                  },
                  key: const ValueKey('weekly-selected-status'),
                  textAlign: TextAlign.end,
                  style: AppTextStyles.bodySmall.copyWith(
                    fontWeight: FontWeight.w700,
                    color: selected.coverage != DayCoverage.complete
                        ? AppColors.textSecondary
                        : selectedOver
                        ? AppColors.error
                        : AppColors.success,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: _topPad + _plotHeight + _labelHeight,
            child: Stack(
              children: [
                for (var h = 0; h <= scaleHours; h++) ...[
                  Positioned(
                    left: 0,
                    width: _axisWidth - 6,
                    top: yFor(h * 60) - 7,
                    child: Text(
                      '${h}h',
                      textAlign: TextAlign.end,
                      style: AppTextStyles.labelSmall.copyWith(
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Positioned(
                    left: _axisWidth,
                    right: 0,
                    top: yFor(h * 60),
                    child: Container(height: 1, color: AppColors.border),
                  ),
                ],
                Positioned(
                  left: _axisWidth,
                  right: 0,
                  top: _topPad,
                  height: _plotHeight + _labelHeight,
                  child: Row(
                    children: [
                      for (final day in days)
                        Expanded(
                          child: _Bar(
                            day: day,
                            heightFactor: day.usage.inMinutes / scaleMinutes,
                            plotHeight: _plotHeight,
                            labelHeight: _labelHeight,
                            over: day.usage > limit,
                            selected: day.weekday == selected.weekday,
                            onTap: () =>
                                setState(() => _selectedWeekday = day.weekday),
                          ),
                        ),
                    ],
                  ),
                ),
                // Daily limit line, drawn over the bars.
                Positioned(
                  key: const ValueKey('weekly-limit-line'),
                  left: _axisWidth,
                  right: 0,
                  top: yFor(limit.inMinutes) - 1,
                  child: IgnorePointer(
                    child: CustomPaint(
                      size: const Size.fromHeight(2),
                      painter: _DashedLinePainter(),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              const _Legend(color: AppColors.navy, label: 'Within limit'),
              const _Legend(color: AppColors.primary, label: 'Over limit'),
              _Legend(
                color: AppColors.accentOrange,
                label: 'Limit ${formatUsageShort(limit)}',
                dashed: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.day,
    required this.heightFactor,
    required this.plotHeight,
    required this.labelHeight,
    required this.over,
    required this.selected,
    required this.onTap,
  });

  final DailyScreenTime day;
  final double heightFactor;
  final double plotHeight;
  final double labelHeight;
  final bool over;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final base = over ? AppColors.primary : AppColors.navy;
    final color = selected ? base : base.withValues(alpha: 0.28);
    return Semantics(
      button: true,
      selected: selected,
      label: day.hasData
          ? '${day.dayName}, ${formatUsageLong(day.usage)}'
          : '${day.dayName}, no data',
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('weekly-bar-${day.weekday}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          children: [
            SizedBox(
              height: plotHeight,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  widthFactor: 0.56,
                  // Unknown day: an empty outline, not a zero-height bar.
                  child: !day.hasData
                      ? Container(
                          key: ValueKey('weekly-no-data-${day.weekday}'),
                          height: 18,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: selected
                                  ? AppColors.textSecondary
                                  : AppColors.borderStrong,
                            ),
                          ),
                          child: Text(
                            '–',
                            style: AppTextStyles.labelSmall.copyWith(
                              fontSize: 10,
                            ),
                          ),
                        )
                      : AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          height: (plotHeight * heightFactor).clamp(
                            2,
                            plotHeight,
                          ),
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(8),
                              bottom: Radius.circular(3),
                            ),
                          ),
                        ),
                ),
              ),
            ),
            SizedBox(
              height: labelHeight,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    day.shortLabel,
                    style: AppTextStyles.bodySmall.copyWith(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                      color: selected
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.accentOrange
      ..strokeWidth = 2;
    const dash = 6.0, gap = 4.0;
    final y = size.height / 2;
    for (var x = 0.0; x < size.width; x += dash + gap) {
      canvas.drawLine(
        Offset(x, y),
        Offset((x + dash).clamp(0, size.width), y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DashedLinePainter old) => false;
}

class _Legend extends StatelessWidget {
  const _Legend({
    required this.color,
    required this.label,
    this.dashed = false,
  });

  final Color color;
  final String label;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: dashed ? 14 : 10,
          height: dashed ? 3 : 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(dashed ? 2 : 3),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: AppTextStyles.bodySmall.copyWith(fontSize: 12)),
      ],
    );
  }
}

/// Weekly average, highest and lowest day, and days over the limit.
class WeeklyStats extends StatelessWidget {
  const WeeklyStats({super.key, required this.week, required this.dailyLimit});

  final WeeklyScreenTime week;
  final Duration dailyLimit;

  @override
  Widget build(BuildContext context) {
    final over = week.daysOverLimit(dailyLimit);
    final known = week.daysWithData.length;
    final highest = week.highest;
    final lowest = week.lowest;
    final partial = week.days.any((d) => d.coverage == DayCoverage.partial);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _StatTile(
                  key: const ValueKey('weekly-average'),
                  icon: Icons.insights_rounded,
                  label: 'Daily average',
                  value: formatUsageShort(week.dailyAverage),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatTile(
                  key: const ValueKey('weekly-highest'),
                  icon: Icons.trending_up_rounded,
                  label: 'Highest',
                  value: highest == null
                      ? '–'
                      : formatUsageShort(highest.usage),
                  detail: highest?.dayName,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatTile(
                  key: const ValueKey('weekly-lowest'),
                  icon: Icons.trending_down_rounded,
                  label: 'Lowest',
                  value: lowest == null ? '–' : formatUsageShort(lowest.usage),
                  detail: lowest?.dayName,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '${formatUsageShort(week.total)} this week · '
          '$over of $known days over your '
          '${formatUsageShort(dailyLimit)} limit',
          key: const ValueKey('weekly-over-limit'),
          style: AppTextStyles.bodySmall,
        ),
        if (known < week.days.length || partial) ...[
          const SizedBox(height: 6),
          Text(
            known < week.days.length
                ? 'Based on $known of ${week.days.length} days. Android keeps '
                      'usage history for only a few days; days opened in '
                      'EYYE24 before then are kept on this phone.'
                : 'Some days are partial: Android had no history for part of '
                      'them.',
            key: const ValueKey('weekly-coverage-note'),
            style: AppTextStyles.bodySmall.copyWith(fontSize: 12),
          ),
        ],
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.detail,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColors.primary),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: AppTextStyles.titleMedium.copyWith(fontSize: 16),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: AppTextStyles.bodySmall.copyWith(fontSize: 11.5),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (detail != null)
            Text(
              detail!,
              style: AppTextStyles.bodySmall.copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
  }
}
