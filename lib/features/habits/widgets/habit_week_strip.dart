import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:motor/motor.dart';

import '../../../core/l10n/locale_week_start.dart';
import '../../../core/motion/app_motion.dart';
import '../../../core/motion/motion_scheme_provider.dart';
import '../../../core/platform/logged_async_value.dart';
import '../../../core/settings/app_settings_provider.dart';
import '../../../core/theme/app_surfaces.dart';
import '../../../core/time/now_provider.dart';
import '../../../data/db/app_database.dart';
import '../../../data/habit_schedules.dart';
import '../../../domain/date_utils.dart';
import '../../../domain/heatmap.dart';
import '../../../domain/week_strip.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../habit_providers.dart';
import 'heatmap_semantics.dart';

/// Seven-day strip under a habit row: this week at a glance, tap a day to log.
///
/// Day states are classified by the same [heatmapDayState] rules as the month
/// and year heatmaps, so a day never changes meaning between views. Adjacent
/// logged days merge into one continuous capsule; today is ringed. Every cell
/// keeps a 48dp target even when the strip has to scroll on very narrow
/// windows. Honors the locale week start and text direction.
class HabitWeekStrip extends ConsumerWidget {
  const HabitWeekStrip({
    required this.habit,
    this.anchor,
    this.onToggleToday,
    this.onSelectDay,
    this.interactive = true,
    super.key,
  });

  final Habit habit;

  /// The day whose week is shown (defaults to today). Today highlighting and
  /// future/backfill rules stay relative to the real today.
  final DateTime? anchor;

  /// Toggles today's check-in. Null disables the today cell.
  final VoidCallback? onToggleToday;

  /// Backfills (or clears) a past day. Null disables past-day taps.
  final ValueChanged<DateTime>? onSelectDay;

  /// False while browsing another day or in a read-only context.
  final bool interactive;

  static const double _cellHeight = 48;
  static const double _minCellWidth = 48;
  static const double _pillRadius = 16;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(nowProvider);
    final settings = ref.watch(appSettingsProvider).loggedValue;
    final firstWeekday = firstWeekdayOf(
      context,
      weekStartsOnMonday: settings?.weekStartsOnMonday,
    );
    final checkins =
        ref.watch(checkinsByHabitProvider)[habit.id] ?? const <HabitCheckin>[];
    final streak = ref.watch(habitStreakProvider(habit.id));
    final relapses =
        ref.watch(relapsesByHabitProvider)[habit.id] ?? const <HabitRelapse>[];
    final paused = ref.watch(
      neutralDaysProvider((
        start: habit.createdAt.toLocal(),
        habitUuid: habit.uuid,
        routineUuid: habit.routineUuid,
      )),
    );

    final days = habitWeekDays(
      today: now,
      anchor: anchor,
      firstWeekday: firstWeekday,
      startDate: habit.createdAt.toLocal(),
      schedule: habit.schedule,
      checkins: {for (final c in checkins) c.date},
      amounts: {
        for (final c in checkins)
          if (c.amount != null) c.date: c.amount!,
      },
      frozenDates: streak.frozenDates,
      targetAmount: habit.targetAmount,
      kind: habit.kind,
      relapses: {for (final r in relapses) r.date},
      pausedDates: paused,
      goalMode: habit.goalMode,
    );

    final cells = [
      for (final day in days)
        _DayCell(
          key: ValueKey('week-day-${formatDate(day.date)}'),
          day: day,
          habit: habit,
          interactive: interactive,
          onToggleToday: onToggleToday,
          onSelectDay: onSelectDay,
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= _minCellWidth * 7) {
          return Row(
            children: [for (final cell in cells) Expanded(child: cell)],
          );
        }
        // Very narrow windows: keep the 48dp target and let the week scroll.
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final cell in cells)
                SizedBox(width: _minCellWidth, child: cell),
            ],
          ),
        );
      },
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.habit,
    required this.interactive,
    required this.onToggleToday,
    required this.onSelectDay,
    super.key,
  });

  final WeekStripDay day;
  final Habit habit;
  final bool interactive;
  final VoidCallback? onToggleToday;
  final ValueChanged<DateTime>? onSelectDay;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final localizations = MaterialLocalizations.of(context);
    final habitColor = Color(habit.color);

    final handler = day.isToday ? onToggleToday : null;
    final backfill = day.isToday ? null : onSelectDay;
    final canTap =
        interactive &&
        day.interactive &&
        (day.isToday ? handler != null : backfill != null);

    void tap() {
      if (day.isToday) {
        handler?.call();
      } else {
        backfill?.call(day.date);
      }
    }

    final weekdayShort = _weekdayLabel(l10n, day.date.weekday);
    final dateLabel = localizations.formatShortMonthDay(day.date);
    final stateLabel = switch (day.state) {
      HeatmapDayState.inactive => day.isFuture ? l10n.a11yStripFuture : '',
      HeatmapDayState.unscheduled => l10n.a11yStripNotScheduled,
      _ => heatmapStateLabel(l10n, day.state),
    };
    final label = stateLabel.isEmpty
        ? '$weekdayShort, $dateLabel'
        : '$weekdayShort, $dateLabel: $stateLabel';

    final palette = _palette(day, scheme, habitColor);

    final radius = day.logged
        ? BorderRadiusDirectional.only(
            topStart: day.mergeStart
                ? const Radius.circular(HabitWeekStrip._pillRadius)
                : Radius.zero,
            bottomStart: day.mergeStart
                ? const Radius.circular(HabitWeekStrip._pillRadius)
                : Radius.zero,
            topEnd: day.mergeEnd
                ? const Radius.circular(HabitWeekStrip._pillRadius)
                : Radius.zero,
            bottomEnd: day.mergeEnd
                ? const Radius.circular(HabitWeekStrip._pillRadius)
                : Radius.zero,
          )
        : const BorderRadiusDirectional.all(
            Radius.circular(HabitWeekStrip._pillRadius),
          );

    return Semantics(
      button: canTap,
      enabled: canTap,
      label: label,
      onTap: canTap ? tap : null,
      excludeSemantics: true,
      child: InkWell(
        onTap: canTap ? tap : null,
        borderRadius: BorderRadius.circular(HabitWeekStrip._pillRadius),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: HabitWeekStrip._cellHeight,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  weekdayShort,
                  maxLines: 1,
                  style: theme.typography.baseline.labelSmall.copyWith(
                    color: day.isToday
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                    fontWeight: day.isToday ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                WeekStripDayMark(
                  fillKey: ValueKey('week-day-fill-${formatDate(day.date)}'),
                  filled: day.logged,
                  fill: palette.fill,
                  text: '${day.date.day}',
                  textStyle: theme.typography.baseline.labelSmall.copyWith(
                    color: palette.text,
                    fontWeight: FontWeight.w700,
                  ),
                  borderRadius: radius,
                  border: palette.border == null
                      ? null
                      : Border.all(
                          color: palette.border!,
                          width: palette.borderWidth,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  _DayPalette _palette(
    WeekStripDay day,
    M3EColorScheme scheme,
    Color habitColor,
  ) {
    return switch (day.state) {
      HeatmapDayState.done => _DayPalette(
        fill: habitColor,
        text: AppSurfaces.onAccent(scheme, habitColor),
        border: day.isToday ? scheme.onSurface : null,
        borderWidth: 2,
      ),
      HeatmapDayState.partial => _DayPalette(
        fill: habitColor.withValues(alpha: 0.35),
        text: scheme.onSurface,
        border: day.isToday ? habitColor : null,
        borderWidth: 2,
      ),
      HeatmapDayState.frozen => _DayPalette(
        fill: scheme.tertiaryContainer,
        text: scheme.onTertiaryContainer,
      ),
      HeatmapDayState.missed => _DayPalette(
        fill: null,
        text: scheme.onSurfaceVariant,
        border: scheme.outlineVariant,
      ),
      HeatmapDayState.todayPending => _DayPalette(
        fill: null,
        text: scheme.onSurface,
        border: habitColor,
        borderWidth: 2,
      ),
      HeatmapDayState.relapsed => _DayPalette(
        fill: scheme.errorContainer,
        text: scheme.onErrorContainer,
      ),
      HeatmapDayState.paused => _DayPalette(
        fill: scheme.surfaceContainerHigh,
        text: scheme.onSurfaceVariant,
      ),
      HeatmapDayState.unscheduled => _DayPalette(
        fill: null,
        text: scheme.onSurfaceVariant.withValues(alpha: 0.6),
      ),
      HeatmapDayState.inactive => _DayPalette(
        fill: null,
        text: scheme.onSurfaceVariant.withValues(alpha: 0.4),
      ),
    };
  }
}

/// The day pill: an effects spring carries a fill change and a spatial spring
/// pops the shape, so a check-in lands instead of snapping.
class WeekStripDayMark extends StatefulWidget {
  const WeekStripDayMark({
    required this.filled,
    required this.fill,
    required this.text,
    required this.textStyle,
    required this.borderRadius,
    this.border,
    this.fillKey,
    super.key,
  });

  /// Whether the day is logged (drives the pop).
  final bool filled;
  final Color? fill;
  final String text;
  final TextStyle textStyle;
  final BorderRadiusDirectional borderRadius;
  final BoxBorder? border;

  /// Key for the painted surface, so tests and transitions can find it.
  final Key? fillKey;

  @override
  State<WeekStripDayMark> createState() => _WeekStripDayMarkState();
}

class _WeekStripDayMarkState extends State<WeekStripDayMark>
    with TickerProviderStateMixin {
  late final SingleMotionController _color;
  late final SingleMotionController _pop;
  Color? _from;
  Color? _to;
  MotionTokens? _applied;

  @override
  void initState() {
    super.initState();
    _from = widget.fill;
    _to = widget.fill;
    _color = SingleMotionController(
      motion: MotionTokens.expressive.effectsFast,
      vsync: this,
      initialValue: 1,
    );
    _pop = SingleMotionController(
      motion: MotionTokens.expressive.spatialFast,
      vsync: this,
      initialValue: 1,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tokens = MotionScope.of(context);
    if (tokens != _applied) {
      _applied = tokens;
      _color.motion = tokens.effectsFast;
      _pop.motion = tokens.spatialFast;
    }
  }

  @override
  void didUpdateWidget(WeekStripDayMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fill != widget.fill) {
      _from = oldWidget.fill;
      _to = widget.fill;
      _color
        ..value = 0
        ..animateTo(1);
    }
    if (oldWidget.filled != widget.filled) {
      _pop
        ..value = 0
        ..animateTo(1);
    }
  }

  @override
  void dispose() {
    _color.dispose();
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_color, _pop]),
      builder: (context, _) {
        final color = Color.lerp(_from, _to, _color.value.clamp(0.0, 1.0));
        return Transform.scale(
          scale: 0.9 + 0.1 * _pop.value,
          child: Container(
            key: widget.fillKey,
            height: 28,
            width: double.infinity,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color,
              borderRadius: widget.borderRadius,
              border: widget.border,
            ),
            child: Text(widget.text, maxLines: 1, style: widget.textStyle),
          ),
        );
      },
    );
  }
}

String _weekdayLabel(AppLocalizations l10n, int weekday) => switch (weekday) {
  DateTime.monday => l10n.weekdayMon,
  DateTime.tuesday => l10n.weekdayTue,
  DateTime.wednesday => l10n.weekdayWed,
  DateTime.thursday => l10n.weekdayThu,
  DateTime.friday => l10n.weekdayFri,
  DateTime.saturday => l10n.weekdaySat,
  _ => l10n.weekdaySun,
};

class _DayPalette {
  const _DayPalette({
    required this.fill,
    required this.text,
    this.border,
    this.borderWidth = 1,
  });

  final Color? fill;
  final Color text;
  final Color? border;
  final double borderWidth;
}
