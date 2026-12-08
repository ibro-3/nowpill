import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:motor/motor.dart';

import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../domain/habit_schedule.dart';
import '../../domain/heatmap.dart';
import '../../features/habits/widgets/heatmap_semantics.dart';
import '../../l10n/generated/app_localizations.dart';
import '../motion/app_motion.dart';
import '../motion/motion_scheme_provider.dart';
import '../theme/app_surfaces.dart';

/// Gap between tiles, in dp. Local decision (brief leaves `gap` open; the
/// year heatmap uses 2dp for 53 columns, a 5-column strip reads better with
/// a touch more air).
const double _tileGap = 3;

/// Tile size bounds in dp (brief local decision).
const double _minTile = 4;
const double _maxTile = 14;

/// Below this container width the strip renders 3 weeks instead of the
/// requested [HabitTileStrip.weeks], rather than shrinking tiles under 4dp.
const double _narrowWidth = 320;

/// How a single day tile is drawn. State is never encoded by color alone:
/// frozen tiles are smaller squares, skipped/relapsed tiles carry a centered
/// dot, paused tiles are hollow outlines, and measurable progress is stepped
/// shading on a full-size square.
enum _TileShape { square, smallSquare, dotted }

/// Days in the strip's trailing window, in render order (week-block
/// columns, rows rotated to start at [firstWeekday]). Extracted for
/// testability; [HabitTileStrip] renders exactly this sequence.
List<DateTime> habitTileStripWindowDays({
  required DateTime today,
  required int weeks,
  required int firstWeekday,
}) {
  final effectiveWeeks = weeks < 1 ? 1 : weeks;
  final t = dateOnly(today);
  final topWeekday = firstWeekday.clamp(DateTime.monday, DateTime.sunday);
  // Constructor (calendar-day) arithmetic, not Duration: across a
  // spring-forward the 23-hour day makes 24h steps land an hour late,
  // which shifts the block weekday alignment and drops the transition
  // Sunday from the window.
  final windowStart = calendarDayOffset(t, -(effectiveWeeks * 7 - 1));

  final days = <DateTime>[];
  for (var w = 0; w < effectiveWeeks; w++) {
    final blockStart = calendarDayOffset(windowStart, w * 7);
    for (var r = 0; r < 7; r++) {
      final targetWeekday = ((topWeekday - 1 + r) % 7) + 1;
      final offset = (targetWeekday - blockStart.weekday + 7) % 7;
      days.add(calendarDayOffset(blockStart, offset));
    }
  }
  return days;
}

/// Non-interactive tile strip showing the last `weeks * 7` days ending
/// today: week columns (trailing 7-day blocks, HabitKit-pattern — not
/// calendar weeks, so the window is always exactly `weeks * 7` elapsed
/// days) × weekday rows rotated to start at [firstWeekday] (resolve it with
/// the locale week-start helper at the call site). Days before [startDate]
/// render as inactive spacers.
///
/// Decoration only: the strip owns exactly one semantics node (the summary
/// from [habitTileStripSummaryLabel]); individual tiles are excluded from
/// semantics and carry no text or icons.
///
/// Shade rule (local decision, HabitKit-pattern): a measurable day's
/// fraction `amounts[key] / targetAmount` quantizes to
/// 0 / 0.2 / 0.4 / 0.6 / 0.8 / 1.0 steps blended from
/// `surfaceContainerHighest` toward [color] via [Color.lerp]; the full step
/// always passes through [AppSurfaces.fill] so it clears 3:1. Frozen tiles
/// use the habit color at 50% on a smaller square; skipped tiles are
/// empty squares with a centered dot; paused tiles are hollow outlines.
///
/// Sizing is computed from a [LayoutBuilder]: tile =
/// `(maxWidth - (weeks-1) * gap) / weeks` capped to 4–14dp; below a 320dp
/// container width the strip drops to 3 weeks rather than shrinking tiles
/// under 4dp.
///
/// Motion: when a day's state or shade changes, the tile's fill rides the
/// effects-fast spring and its scale rides the spatial-fast spring (the
/// `SpringPress`-style retarget-in-build pattern from the detail heatmap).
/// Under reduced motion the standard tokens apply and no scale pop occurs.
class HabitTileStrip extends StatelessWidget {
  const HabitTileStrip({
    required this.schedule,
    required this.today,
    required this.startDate,
    required this.checkins,
    required this.frozenDates,
    required this.color,
    required this.habitName,
    this.amounts = const {},
    this.targetAmount,
    this.skippedDates = const {},
    this.pausedDates = const {},
    this.kind = HabitKind.build,
    this.relapses = const {},
    this.weeks = 5,
    this.firstWeekday = DateTime.monday,
    super.key,
  });

  /// When the habit is due (see [heatmapDayState]).
  final HabitSchedule schedule;

  /// The current day; the strip's window ends with its week.
  final DateTime today;

  /// The habit's first day; earlier cells are inactive.
  final DateTime startDate;

  /// Checked-in dates (`yyyy-MM-dd`).
  final Set<String> checkins;

  /// Freeze-bridged period keys (`yyyy-MM-dd`, see [heatmapDayState]).
  final Set<String> frozenDates;

  /// The habit's brand color (fills only, never text).
  final Color color;

  /// Habit name used in the single strip summary semantics label.
  final String habitName;

  /// Logged amounts per day for measurable habits (`yyyy-MM-dd` → amount).
  final Map<String, double> amounts;

  /// Numeric daily goal for measurable habits (null = classic).
  final double? targetAmount;

  /// Days the user explicitly skipped (`yyyy-MM-dd`, schema v10).
  final Set<String> skippedDates;

  /// Days inside a planned vacation (`yyyy-MM-dd`).
  final Set<String> pausedDates;

  /// Quit habits render clean/relapsed days instead of check-ins.
  final HabitKind kind;

  /// Days with a logged relapse (`yyyy-MM-dd`).
  final Set<String> relapses;

  /// Requested week columns (before the narrow-width reduction to 3).
  final int weeks;

  /// ISO weekday (1 = Monday … 7 = Sunday) of the top row.
  final int firstWeekday;

  /// Quantized shade step (0–1 in 0.2 increments) for a measurable day, or
  /// null when the day has no logged amount / the habit has no target.
  double? _stepFor(String key) {
    final amount = amounts[key];
    final target = targetAmount;
    if (amount == null || target == null || target <= 0) return null;
    final fraction = (amount / target).clamp(0.0, 1.0);
    var step = (fraction * 5).round() / 5;
    if (amount > 0 && step == 0) step = 0.2;
    return step;
  }

  /// Target palette for one day state. [step] is the quantized measurable
  /// fraction from [_stepFor] (null when not measurable).
  ({Color fill, Color? border, Color? dot, _TileShape shape}) _palette(
    M3EColorScheme scheme,
    HeatmapDayState state,
    double? step,
  ) {
    final empty = scheme.surfaceContainerHighest;
    const transparent = Color(0x00000000);
    Color shaded(double s) =>
        s >= 1 ? AppSurfaces.fill(scheme, color) : Color.lerp(empty, color, s)!;
    switch (state) {
      case HeatmapDayState.done:
        return (
          fill: shaded(1),
          border: null,
          dot: null,
          shape: _TileShape.square,
        );
      case HeatmapDayState.partial:
        return (
          fill: shaded(step ?? 0.4),
          border: null,
          dot: null,
          shape: _TileShape.square,
        );
      case HeatmapDayState.frozen:
        return (
          fill: Color.lerp(empty, color, 0.5)!,
          border: null,
          dot: null,
          shape: _TileShape.smallSquare,
        );
      case HeatmapDayState.skipped:
        return (
          fill: empty,
          border: null,
          dot: scheme.onSurfaceVariant,
          shape: _TileShape.dotted,
        );
      case HeatmapDayState.paused:
        return (
          fill: transparent,
          border: scheme.outline.withValues(alpha: 0.7),
          dot: null,
          shape: _TileShape.square,
        );
      case HeatmapDayState.relapsed:
        return (
          fill: Color.lerp(empty, scheme.error, 0.55)!,
          border: null,
          dot: scheme.error,
          shape: _TileShape.dotted,
        );
      case HeatmapDayState.missed:
        return (
          fill: Color.lerp(empty, scheme.error, 0.25)!,
          border: null,
          dot: null,
          shape: _TileShape.square,
        );
      case HeatmapDayState.todayPending:
        // Amounts logged without a matching check-in (the strip's caller
        // normally keeps the two in sync) still shade by fraction.
        if (step != null && step > 0) {
          return (
            fill: shaded(step),
            border: null,
            dot: null,
            shape: _TileShape.square,
          );
        }
        return (
          fill: empty,
          border: AppSurfaces.fill(scheme, color),
          dot: null,
          shape: _TileShape.square,
        );
      case HeatmapDayState.unscheduled:
        return (fill: empty, border: null, dot: null, shape: _TileShape.square);
      case HeatmapDayState.inactive:
        return (
          fill: transparent,
          border: null,
          dot: null,
          shape: _TileShape.square,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = M3ETheme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final t = dateOnly(today);
    final start = dateOnly(startDate);
    final topWeekday = firstWeekday.clamp(DateTime.monday, DateTime.sunday);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        var effectiveWeeks = weeks < 1 ? 1 : weeks;
        if (maxWidth.isFinite &&
            maxWidth < _narrowWidth &&
            effectiveWeeks > 3) {
          effectiveWeeks = 3;
        }
        var tile = _maxTile;
        if (maxWidth.isFinite) {
          tile = ((maxWidth - (effectiveWeeks - 1) * _tileGap) / effectiveWeeks)
              .clamp(_minTile, _maxTile);
        }

        // Trailing window of exactly effectiveWeeks*7 elapsed days ending
        // today, grouped into 7-day block columns; within a column rows run
        // from the locale week-start weekday (rotated), so every row holds
        // one weekday across all columns.
        final windowDays = habitTileStripWindowDays(
          today: t,
          weeks: effectiveWeeks,
          firstWeekday: topWeekday,
        );

        final days = <({DateTime day, HeatmapDayState state})>[];
        var completed = 0;
        var total = 0;
        for (final day in windowDays) {
          final state = heatmapDayState(
            day: day,
            today: t,
            startDate: start,
            schedule: schedule,
            checkins: checkins,
            frozenDates: frozenDates,
            targetAmount: targetAmount,
            amounts: amounts,
            kind: kind,
            relapses: relapses,
            pausedDates: pausedDates,
            skippedDates: skippedDates,
          );
          days.add((day: day, state: state));
          if (!day.isBefore(start) && !day.isAfter(t)) {
            total++;
            if (state == HeatmapDayState.done) completed++;
          }
        }

        return Semantics(
          key: const ValueKey('habit-tile-strip'),
          container: true,
          label: habitTileStripSummaryLabel(
            l10n,
            habitName: habitName,
            completed: completed,
            total: total,
          ),
          child: ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var w = 0; w < effectiveWeeks; w++) ...[
                  if (w > 0) const SizedBox(width: _tileGap),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var d = 0; d < 7; d++) ...[
                        if (d > 0) const SizedBox(height: _tileGap),
                        _dayTile(scheme, days[w * 7 + d], tile),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _dayTile(
    M3EColorScheme scheme,
    ({DateTime day, HeatmapDayState state}) entry,
    double tile,
  ) {
    final palette = _palette(
      scheme,
      entry.state,
      _stepFor(formatDate(entry.day)),
    );
    return _HabitTile(
      day: entry.day,
      tileSize: tile,
      fill: palette.fill,
      border: palette.border,
      dot: palette.dot,
      shape: palette.shape,
    );
  }
}

/// One strip day: a square decoration whose fill rides the effects-fast
/// spring and whose scale pops on the spatial-fast spring when its palette
/// changes (the detail heatmap cell's retarget pattern). Under reduced
/// motion the standard tokens apply and the pop is skipped entirely.
class _HabitTile extends StatefulWidget {
  const _HabitTile({
    required this.day,
    required this.tileSize,
    required this.fill,
    required this.border,
    required this.dot,
    required this.shape,
  });

  final DateTime day;
  final double tileSize;
  final Color fill;
  final Color? border;
  final Color? dot;
  final _TileShape shape;

  @override
  State<_HabitTile> createState() => _HabitTileState();
}

class _HabitTileState extends State<_HabitTile> with TickerProviderStateMixin {
  static const Color _transparent = Color(0x00000000);

  late final SingleMotionController _popShape;
  late final SingleMotionController _popColor;
  late Color _fromFill;
  late Color _fromBorder;
  late bool _fromHasBorder;
  late Color? _fromDot;

  @override
  void initState() {
    super.initState();
    _fromFill = widget.fill;
    _fromBorder = widget.border ?? _transparent;
    _fromHasBorder = widget.border != null;
    _fromDot = widget.dot;
    _popShape = SingleMotionController(
      motion: MotionTokens.expressive.spatialFast,
      vsync: this,
      initialValue: 1,
    );
    _popColor = SingleMotionController(
      motion: MotionTokens.expressive.effectsFast,
      vsync: this,
      initialValue: 1,
    );
  }

  @override
  void didUpdateWidget(_HabitTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fill != widget.fill ||
        oldWidget.border != widget.border ||
        oldWidget.dot != widget.dot ||
        oldWidget.shape != widget.shape) {
      _fromFill = oldWidget.fill;
      _fromBorder = oldWidget.border ?? _transparent;
      _fromHasBorder = oldWidget.border != null;
      _fromDot = oldWidget.dot;
      _popShape
        ..value = 0
        ..animateTo(1);
      _popColor
        ..value = 0
        ..animateTo(1);
    }
  }

  @override
  void dispose() {
    _popShape.dispose();
    _popColor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = MotionScope.of(context);
    // Retarget both springs in flight on a scheme switch.
    _popShape.motion = tokens.spatialFast;
    _popColor.motion = tokens.effectsFast;

    final key = formatDate(widget.day);
    final tile = widget.tileSize;
    final paintedSize = widget.shape == _TileShape.smallSquare
        ? tile * 0.65
        : tile;

    return SizedBox(
      width: tile,
      height: tile,
      child: Center(
        child: AnimatedBuilder(
          animation: Listenable.merge([_popShape, _popColor]),
          builder: (context, _) {
            final colorT = _popColor.value.clamp(0.0, 1.0);
            final fill = Color.lerp(_fromFill, widget.fill, colorT)!;
            final borderColor = Color.lerp(
              _fromBorder,
              widget.border ?? _transparent,
              colorT,
            )!;
            final showBorder = widget.border != null || _fromHasBorder;
            // One springy pop on palette change; reduced motion kills the
            // pop outright (the color still rides the standard effects
            // spring, which never overshoots).
            final shapeT = _popShape.value;
            final pop = tokens.reduced
                ? 1.0
                : 1 + 0.10 * (4 * shapeT * (1 - shapeT));
            final dotSize = (tile * 0.42).clamp(1.0, tile);
            return Transform.scale(
              scale: pop,
              child: Container(
                key: ValueKey('habit-tile-$key'),
                width: paintedSize,
                height: paintedSize,
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(
                    paintedSize >= 8 ? AppShape.xsmall : 0,
                  ),
                  border: showBorder
                      ? Border.all(color: borderColor, width: 1.2)
                      : null,
                ),
                child: widget.shape == _TileShape.dotted
                    ? Center(
                        child: Container(
                          key: ValueKey('habit-tile-$key-dot'),
                          width: dotSize,
                          height: dotSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color.lerp(
                              _fromDot ?? _transparent,
                              widget.dot ?? _transparent,
                              colorT,
                            ),
                          ),
                        ),
                      )
                    : null,
              ),
            );
          },
        ),
      ),
    );
  }
}
