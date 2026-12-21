import 'date_utils.dart';
import 'enums.dart';
import 'habit_schedule.dart';
import 'heatmap.dart';

/// Days older than this can no longer be backfilled (matches the heatmaps).
const int weekStripBackfillWindow = 30;

/// One day cell in a habit's week strip.
///
/// [mergeStart] / [mergeEnd] describe runs of logged days so the widget can
/// draw adjacent check-ins as one continuous capsule, Grit-style.
class WeekStripDay {
  const WeekStripDay({
    required this.date,
    required this.state,
    required this.isToday,
    required this.isFuture,
    required this.progress,
    required this.backfillable,
    required this.mergeStart,
    required this.mergeEnd,
  });

  final DateTime date;
  final HeatmapDayState state;
  final bool isToday;

  /// Whether this day is after today (inactive for that reason).
  final bool isFuture;

  /// Measurable progress 0…1 (1 for a completed classic day, 0 otherwise).
  final double progress;

  /// Whether this past day may still be backfilled.
  final bool backfillable;

  /// Whether this day begins a run of logged days.
  final bool mergeStart;

  /// Whether this day ends a run of logged days.
  final bool mergeEnd;

  /// A check-in exists on this day (done or partial).
  bool get logged =>
      state == HeatmapDayState.done || state == HeatmapDayState.partial;

  /// Today or a past day that may be edited.
  bool get interactive => isToday || backfillable;
}

/// The seven days of the week containing [today], ordered from [firstWeekday].
///
/// Day states come from [heatmapDayState], so a day means the same thing here
/// as it does in the month and year heatmaps. Pure: the widget only renders
/// what this returns.
List<WeekStripDay> habitWeekDays({
  required DateTime today,
  required int firstWeekday,
  required DateTime startDate,
  required HabitSchedule schedule,
  required Set<String> checkins,
  DateTime? anchor,
  Map<String, double> amounts = const {},
  Set<String> frozenDates = const {},
  double? targetAmount,
  HabitKind kind = HabitKind.build,
  Set<String> relapses = const {},
  Set<String> pausedDates = const {},
  GoalMode goalMode = GoalMode.atLeast,
  int backfillWindow = weekStripBackfillWindow,
}) {
  final t = dateOnly(today);
  final start = dateOnly(startDate);
  final weekStart = startOfWeek(
    dateOnly(anchor ?? today),
    firstWeekday: firstWeekday,
  );

  final dates = [
    for (var i = 0; i < 7; i++)
      DateTime(weekStart.year, weekStart.month, weekStart.day + i),
  ];
  final states = [
    for (final day in dates)
      heatmapDayState(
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
        goalMode: goalMode,
      ),
  ];
  // Runs merge only around real check-ins: a quit habit's clean days are
  // "done" but should not form a continuous pill.
  final logged = [for (final day in dates) checkins.contains(formatDate(day))];

  return [
    for (var i = 0; i < 7; i++)
      WeekStripDay(
        date: dates[i],
        state: states[i],
        isToday: daysBetween(dates[i], t) == 0,
        isFuture: dates[i].isAfter(t),
        progress: _progress(
          states[i],
          amounts[formatDate(dates[i])],
          targetAmount,
        ),
        backfillable:
            daysBetween(dates[i], t) > 0 &&
            daysBetween(dates[i], t) <= backfillWindow &&
            !dates[i].isBefore(start),
        mergeStart: logged[i] && (i == 0 || !logged[i - 1]),
        mergeEnd: logged[i] && (i == 6 || !logged[i + 1]),
      ),
  ];
}

double _progress(HeatmapDayState state, double? amount, double? targetAmount) {
  if (state != HeatmapDayState.done && state != HeatmapDayState.partial) {
    return 0;
  }
  if (targetAmount == null || targetAmount <= 0 || amount == null) {
    return state == HeatmapDayState.done ? 1 : 0;
  }
  return (amount / targetAmount).clamp(0.0, 1.0);
}
