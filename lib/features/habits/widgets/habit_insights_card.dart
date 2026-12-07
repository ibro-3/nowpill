import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:motor/motor.dart';

import '../../../core/motion/app_motion.dart';
import '../../../core/motion/motion_scheme_provider.dart';
import '../../../core/widgets/connected_choice_group.dart';
import '../../../core/widgets/spring_progress.dart';
import '../../../domain/habit_strength_engine.dart';
import '../../../domain/insights_engine.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Shared description of an insight's numerators, e.g. "3 of 10 days".
String insightDetail(AppLocalizations l10n, HabitInsight insight) {
  if (insight.isWeekly) {
    return l10n.insightWeeks(insight.completed, insight.tracked);
  }
  if (insight.isMonthly) {
    return l10n.insightMonths(insight.completed, insight.tracked);
  }
  if (insight.isQuit) {
    return l10n.insightCleanDays(insight.completed, insight.tracked);
  }
  return l10n.insightDays(insight.completed, insight.tracked);
}

/// Compact completion insights for one habit: rate over a trailing window,
/// progress bar, and the strongest weekday (or relapse count for quit habits).
class HabitInsightsCard extends StatelessWidget {
  const HabitInsightsCard({
    required this.insight,
    required this.range,
    required this.onRangeChanged,
    super.key,
  });

  final HabitInsight insight;
  final InsightRange range;
  final ValueChanged<InsightRange> onRangeChanged;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    return M3ECard(
      key: const ValueKey('habit-insights'),
      variant: M3ECardVariant.filled,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.insightTitle,
            style: theme.typography.emphasized.titleSmall,
          ),
          const SizedBox(height: 8),
          ConnectedChoiceGroup<InsightRange>(
            values: InsightRange.values,
            labels: [l10n.statsRange30, l10n.statsRange90],
            selected: range,
            onChanged: onRangeChanged,
          ),
          const SizedBox(height: 16),
          if (!insight.hasHistory)
            Text(
              l10n.insightNoHistory,
              style: theme.typography.baseline.bodyMedium.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            )
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '${insight.percent}%',
                  style: theme.typography.emphasized.headlineSmall.copyWith(
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    insightDetail(l10n, insight),
                    style: theme.typography.baseline.labelMedium.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SpringWavyProgressBar(
              value: insight.rate ?? 0,
              color: scheme.primary,
              semanticsLabel: l10n.a11yInsightProgress(insight.percent),
            ),
            const SizedBox(height: 12),
            if (insight.isQuit)
              Text(
                l10n.insightRelapses(insight.relapses),
                style: theme.typography.baseline.labelMedium.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              )
            else if (insight.bestWeekday != null)
              Row(
                children: [
                  Icon(
                    M3EIcons.calendar_month,
                    size: 16,
                    color: scheme.tertiary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      insight.isPeriodBased
                          ? l10n.insightMostActiveDay(
                              weekdayName(l10n, insight.bestWeekday!),
                            )
                          : l10n.insightBestDay(
                              weekdayName(l10n, insight.bestWeekday!),
                            ),
                      style: theme.typography.baseline.labelMedium.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            if (!insight.isQuit) ...[
              const SizedBox(height: 8),
              Text(
                l10n.insightNeutralHint,
                style: theme.typography.baseline.labelSmall.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  /// ISO weekday (1 = Mon … 7 = Sun) to a localized full name.
  static String weekdayName(AppLocalizations l10n, int weekday) {
    return switch (weekday) {
      1 => l10n.weekdayMonday,
      2 => l10n.weekdayTuesday,
      3 => l10n.weekdayWednesday,
      4 => l10n.weekdayThursday,
      5 => l10n.weekdayFriday,
      6 => l10n.weekdaySaturday,
      7 => l10n.weekdaySunday,
      _ => '',
    };
  }
}

/// The habit-strength score card: the current score as a large emphasized
/// rolling number, the week-over-week delta, and the score series as a
/// line chart.
///
/// Motion roles follow the app discipline, with a separate controller per
/// role: the rolling digits slide on `spatialDefault` geometry (the
/// odometer pattern, crossfade on effects), the chart reveal is a spatial
/// clip fraction on `spatialSlow` (never an opacity fade of the whole
/// chart), and the line color rides `effectsFast`. Under reduced motion
/// every value renders at its final state with no travel.
class HabitStrengthCard extends StatefulWidget {
  const HabitStrengthCard({
    required this.strength,
    required this.weekDelta,
    super.key,
  });

  final StrengthResult strength;

  /// Score change over the trailing week (insights layer), or null when
  /// there is no series yet.
  final double? weekDelta;

  @override
  State<HabitStrengthCard> createState() => _HabitStrengthCardState();
}

class _HabitStrengthCardState extends State<HabitStrengthCard>
    with TickerProviderStateMixin {
  late final SingleMotionController _reveal;
  late final SingleMotionController _lineColor;
  late final SingleMotionController _slide;
  late final SingleMotionController _fade;
  late int _previousScore;
  late int _currentScore;
  bool _forward = true;

  @override
  void initState() {
    super.initState();
    _previousScore = widget.strength.current.round();
    _currentScore = _previousScore;
    _reveal = SingleMotionController(
      motion: MotionTokens.expressive.spatialSlow,
      vsync: this,
      initialValue: 0,
    )..animateTo(1);
    _lineColor = SingleMotionController(
      motion: MotionTokens.expressive.effectsFast,
      vsync: this,
      initialValue: 0,
    )..animateTo(1);
    _slide = SingleMotionController(
      motion: MotionTokens.expressive.spatialDefault,
      vsync: this,
      initialValue: 1,
    );
    _fade = SingleMotionController(
      motion: MotionTokens.expressive.effectsDefault,
      vsync: this,
      initialValue: 1,
    );
  }

  @override
  void didUpdateWidget(HabitStrengthCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.strength.current.round();
    if (next != _currentScore) {
      _previousScore = _currentScore;
      _currentScore = next;
      _forward = next >= _previousScore;
      _slide
        ..value = 0
        ..animateTo(1);
      _fade
        ..value = 0
        ..animateTo(1);
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    _lineColor.dispose();
    _slide.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final tokens = MotionScope.of(context);
    // Retarget every spring in flight on a scheme switch.
    _reveal.motion = tokens.spatialSlow;
    _lineColor.motion = tokens.effectsFast;
    _slide.motion = tokens.spatialDefault;
    _fade.motion = tokens.effectsDefault;

    final score = widget.strength.current.round();
    final delta = widget.weekDelta?.round() ?? 0;
    final semanticsLabel = delta > 0
        ? l10n.a11yStrengthUp(score, delta)
        : delta < 0
        ? l10n.a11yStrengthDown(score, -delta)
        : l10n.a11yStrengthSame(score);
    final deltaText = delta > 0
        ? l10n.strengthUpThisWeek(delta)
        : delta < 0
        ? l10n.strengthDownThisWeek(-delta)
        : l10n.strengthSameThisWeek;
    final deltaColor = delta < 0 ? scheme.error : scheme.primary;

    return M3ECard(
      key: const ValueKey('habit-strength'),
      variant: M3ECardVariant.filled,
      padding: const EdgeInsets.all(16),
      child: Semantics(
        container: true,
        label: semanticsLabel,
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    l10n.strengthTitle,
                    style: theme.typography.emphasized.titleSmall,
                  ),
                  const Spacer(),
                  if (delta != 0)
                    Icon(
                      delta > 0
                          ? M3EIcons.arrow_upward
                          : M3EIcons.arrow_downward,
                      size: 14,
                      color: deltaColor,
                    ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      deltaText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.baseline.labelMedium.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  _RollingScore(
                    slide: _slide,
                    fade: _fade,
                    previous: _previousScore,
                    current: _currentScore,
                    forward: _forward,
                    reduced: tokens.reduced,
                    style: theme.typography.emphasized.displaySmall.copyWith(
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '/ 100',
                    style: theme.typography.baseline.titleMedium.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (widget.strength.series.isNotEmpty)
                _StrengthChart(
                  series: widget.strength.series,
                  reveal: _reveal,
                  lineColor: _lineColor,
                  reduced: tokens.reduced,
                  trackColor: scheme.outlineVariant,
                  finalColor: scheme.primary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The rolling score digits: outgoing slides away, incoming slides in
/// (spatial geometry), crossfaded on the effects spring — the streak
/// odometer pattern at display size. Under reduced motion the current
/// score renders directly.
class _RollingScore extends StatelessWidget {
  const _RollingScore({
    required this.slide,
    required this.fade,
    required this.previous,
    required this.current,
    required this.forward,
    required this.reduced,
    required this.style,
  });

  final SingleMotionController slide;
  final SingleMotionController fade;
  final int previous;
  final int current;
  final bool forward;
  final bool reduced;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    if (reduced) return Text('$current', style: style);
    return AnimatedBuilder(
      animation: Listenable.merge([slide, fade]),
      builder: (context, _) {
        final t = slide.value.clamp(0.0, 1.0);
        final f = fade.value.clamp(0.0, 1.0);
        final dir = forward ? 1.0 : -1.0;
        return ClipRect(
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Opacity(opacity: 0, child: Text('$current', style: style)),
              Positioned.fill(
                child: FractionalTranslation(
                  translation: Offset(0, -dir * t),
                  child: Opacity(
                    opacity: 1 - f,
                    child: Align(
                      alignment: Alignment.center,
                      child: Text('$previous', style: style),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: FractionalTranslation(
                  translation: Offset(0, dir * (1 - t)),
                  child: Opacity(
                    opacity: f,
                    child: Align(
                      alignment: Alignment.center,
                      child: Text('$current', style: style),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The strength series line chart. The reveal is geometric: a spatial
/// spring drives how much of the chart's width is clipped in, while the
/// line color rides the effects spring — the chart itself is never faded
/// as a whole. Under reduced motion the full chart renders at once.
class _StrengthChart extends StatelessWidget {
  const _StrengthChart({
    required this.series,
    required this.reveal,
    required this.lineColor,
    required this.reduced,
    required this.trackColor,
    required this.finalColor,
  });

  final List<({DateTime day, double score})> series;
  final SingleMotionController reveal;
  final SingleMotionController lineColor;
  final bool reduced;
  final Color trackColor;
  final Color finalColor;

  Widget _chart(Color line) {
    final spots = <FlSpot>[
      for (var i = 0; i < series.length; i++)
        FlSpot(i.toDouble(), series[i].score),
    ];
    // A single point has no line to draw; pad a flat segment.
    if (spots.length == 1) spots.add(FlSpot(1, spots.first.y));
    return LineChart(
      LineChartData(
        minX: 0,
        maxX: (spots.length - 1).toDouble(),
        minY: 0,
        maxY: 100,
        lineTouchData: const LineTouchData(enabled: false),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: 25,
          getDrawingHorizontalLine: (value) =>
              FlLine(color: trackColor.withValues(alpha: 0.35), strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        titlesData: const FlTitlesData(
          topTitles: AxisTitles(),
          rightTitles: AxisTitles(),
          leftTitles: AxisTitles(),
          bottomTitles: AxisTitles(),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            curveSmoothness: 0.25,
            preventCurveOverShooting: true,
            color: line,
            barWidth: 3,
            isStrokeCapRound: true,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              color: line.withValues(alpha: 0.12),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const height = 120.0;
    if (reduced) {
      return SizedBox(height: height, child: _chart(finalColor));
    }
    return AnimatedBuilder(
      animation: Listenable.merge([reveal, lineColor]),
      builder: (context, _) {
        final fraction = reveal.value.clamp(0.0, 1.0);
        final line = Color.lerp(
          trackColor,
          finalColor,
          lineColor.value.clamp(0.0, 1.0),
        )!;
        return LayoutBuilder(
          builder: (context, constraints) => ClipRect(
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: fraction,
              child: SizedBox(
                width: constraints.maxWidth,
                height: height,
                child: _chart(line),
              ),
            ),
          ),
        );
      },
    );
  }
}
