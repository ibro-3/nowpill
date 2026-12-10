import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../../../core/widgets/spring_draw_on.dart';
import '../../../domain/stats_engine.dart';
import '../../../l10n/generated/app_localizations.dart';

/// 30-day completion trend: habit check-ins as one smooth line with a soft
/// area fill.
///
/// The line draws itself on left→right: [SpringDrawOn] exposes a 0→1 spring
/// progress and the spots are clamped to the path length it covers, so the
/// stroke tip never passes its final extent (the axis range stays fixed).
class TrendChart extends StatelessWidget {
  const TrendChart({required this.trend, super.key});

  final List<DayCount> trend;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final scheme = theme.colorScheme;
    if (trend.isEmpty) return const SizedBox(height: 180);

    final maxY = _niceMax(
      trend.fold<int>(0, (m, d) => d.total > m ? d.total : m),
    );
    final labelStyle = theme.typography.baseline.labelSmall.copyWith(
      color: scheme.onSurfaceVariant,
    );

    Widget chart(double progress) => LineChart(
      _data(
        progress: progress,
        maxY: maxY,
        labelStyle: labelStyle,
        scheme: scheme,
      ),
      // The draw-on spring is the only animation; fl_chart's implicit tween
      // would be a second, lagging layer over the same geometry.
      duration: Duration.zero,
    );

    return Semantics(
      container: true,
      label: AppLocalizations.of(context).a11yTrend,
      child: Center(
        // Keep the 30-point line to a readable aspect ratio on desktop.
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SizedBox(
            height: 180,
            child: SpringDrawOn(
              child: chart(1),
              progressBuilder: (context, progress, child) =>
                  progress >= 1 ? child : chart(progress),
            ),
          ),
        ),
      ),
    );
  }

  LineChartData _data({
    required double progress,
    required double maxY,
    required TextStyle labelStyle,
    required M3EColorScheme scheme,
  }) {
    return LineChartData(
      minY: 0,
      maxY: maxY,
      minX: 0,
      maxX: (trend.length - 1).toDouble(),
      lineTouchData: const LineTouchData(enabled: false),
      gridData: FlGridData(
        show: true,
        drawVerticalLine: false,
        horizontalInterval: maxY / 3,
        getDrawingHorizontalLine: (value) => FlLine(
          color: scheme.outlineVariant.withValues(alpha: 0.4),
          strokeWidth: 1,
        ),
      ),
      borderData: FlBorderData(show: false),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(),
        rightTitles: const AxisTitles(),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 28,
            interval: maxY / 3,
            getTitlesWidget: (value, meta) => SideTitleWidget(
              meta: meta,
              child: Text(value.toInt().toString(), style: labelStyle),
            ),
          ),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 24,
            interval: 7,
            getTitlesWidget: (value, meta) {
              final i = value.toInt();
              if (i < 0 || i >= trend.length) {
                return const SizedBox.shrink();
              }
              final day = trend[i].day;
              return SideTitleWidget(
                meta: meta,
                child: Text('${day.month}/${day.day}', style: labelStyle),
              );
            },
          ),
        ),
      ),
      lineBarsData: [
        LineChartBarData(
          spots: _visibleSpots(progress),
          isCurved: true,
          curveSmoothness: 0.25,
          preventCurveOverShooting: true,
          color: scheme.primary,
          barWidth: 3,
          isStrokeCapRound: true,
          dotData: const FlDotData(show: false),
          belowBarData: BarAreaData(
            show: true,
            color: scheme.primary.withValues(alpha: 0.12),
          ),
        ),
      ],
    );
  }

  /// The prefix of the trend a draw-on at [progress] has reached, with the
  /// final segment interpolated so the tip moves continuously.
  List<FlSpot> _visibleSpots(double progress) {
    final t = progress.clamp(0.0, 1.0);
    if (t <= 0) return const [];
    if (trend.length == 1) {
      return [FlSpot(0, trend.first.habitCheckins.toDouble())];
    }
    final visibleX = (trend.length - 1) * t;
    final spots = <FlSpot>[];
    for (var i = 0; i < trend.length; i++) {
      final x = i.toDouble();
      if (x <= visibleX) {
        spots.add(FlSpot(x, trend[i].habitCheckins.toDouble()));
        continue;
      }
      // The cut lands inside this segment: interpolate the tip.
      final previousX = (i - 1).toDouble();
      final segment = x - previousX;
      final local = (visibleX - previousX) / segment;
      if (local > 0) {
        final from = trend[i - 1].habitCheckins.toDouble();
        final to = trend[i].habitCheckins.toDouble();
        spots.add(FlSpot(visibleX, from + (to - from) * local));
      }
      break;
    }
    return spots;
  }

  /// Rounds the axis maximum up to a friendly number so gridlines land on
  /// integers (at least 3 so the chart never looks flat-lined at zero).
  double _niceMax(int maxValue) {
    if (maxValue <= 3) return 3;
    final step = maxValue <= 6 ? 2 : (maxValue / 3).ceil();
    return (step * 3).toDouble();
  }
}
