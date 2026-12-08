import 'date_utils.dart';
import 'enums.dart';
import 'habit_schedule.dart';
import 'streak_engine.dart' show dayMeetsGoal;
import 'vacation.dart';

/// The derived strength of a habit: an exponential moving average of daily
/// goal observations, scaled to 0–100. Purely derived from check-in history,
/// so editing a habit's schedule or target automatically recomputes it.
///
/// This is a clean-room implementation from the plan's description of a
/// Loop-style strength score — no Loop code was ported. The smoothing
/// constants ([kStrengthAlphaDay], [kStrengthAlphaWeek],
/// [kStrengthAlphaMonth]) and the frozen-day observation
/// ([kStrengthFrozenObservation]) are **local decisions** fixed by the plan;
/// they are neither M3 values nor claimed to equal Loop's constants.
class StrengthResult {
  const StrengthResult({required this.current, required this.series});

  /// Current strength, 0–100.
  final double current;

  /// Strength after each scheduled day (day-based habits) or period
  /// (weekly/monthly habits), oldest first. Skipped and paused days/periods
  /// carry the previous score forward without an entry. For period habits
  /// the `day` field is the period key: the week's Monday or the month's
  /// first day.
  final List<({DateTime day, double score})> series;

  static const StrengthResult empty = StrengthResult(current: 0, series: []);
}

/// Observation given to a frozen day/period (local decision, see above).
const double kStrengthFrozenObservation = 0.5;

/// EMA alpha per scheduled day (local decision).
const double kStrengthAlphaDay = 0.08;

/// EMA alpha per week (local decision).
const double kStrengthAlphaWeek = 0.35;

/// EMA alpha per calendar month (local decision).
const double kStrengthAlphaMonth = 0.6;

/// Computes a habit's strength from its check-in history.
///
/// Iterates scheduled days (or periods, for weekly/monthly targets) from
/// [startDate] to [today]. Each step's observation is:
///
/// * `1.0` when the goal was met ([dayMeetsGoal]: a full check-in, or a
///   measurable amount at/above [targetAmount]; a check-in without an amount
///   counts as full),
/// * else `clamp(amount / target, 0, 1)` for measurable partial progress,
/// * else `0.0` for a plain miss,
/// * [kStrengthFrozenObservation] when the day/period key is in
///   [frozenDates] (a period that met its target still observes 1.0 —
///   goal-met takes precedence over frozen at every cadence).
///
/// Skipped and paused days are not updated at all: the previous score carries
/// forward and no series entry is produced (a real check-in on such a day
/// still counts, mirroring the streak engine). Weekly/monthly periods observe
/// `clamp(completions / target, 0, 1)` and are skipped entirely only when
/// every active day is skipped/paused. Quit habits observe `1.0` per
/// non-relapse day and `0.0` on a relapse day.
///
/// The score updates as `s += alpha * (observation - s)` starting from 0,
/// with the per-cadence alphas above; `current = 100 * s`.
///
/// [anchor] is the every-N-days anchor (the habit's start date); it defaults
/// to [startDate], matching how the streak engine passes the anchor.
StrengthResult computeHabitStrength({
  required HabitSchedule schedule,
  required Set<String> checkins,
  required DateTime today,
  required DateTime startDate,
  DateTime? anchor,
  double? targetAmount,
  Map<String, double> amounts = const {},
  Set<String> frozenDates = const {},
  Set<String> skippedDates = const {},
  Set<String> pausedDates = const {},
  HabitKind kind = HabitKind.build,
  Set<String> relapses = const {},
}) {
  final start = dateOnly(startDate);
  final end = dateOnly(today);
  if (start.isAfter(end)) return StrengthResult.empty;

  // Skips and pauses are both neutral (no update) for strength purposes,
  // exactly as in the streak engine.
  final neutral = {...pausedDates, ...skippedDates};
  final series = <({DateTime day, double score})>[];
  var s = 0.0;

  void update(DateTime day, double observation, double alpha) {
    s += alpha * (observation - s);
    series.add((day: day, score: 100 * s));
  }

  double dayObservation(String key) {
    if (checkins.contains(key) && dayMeetsGoal(key, targetAmount, amounts)) {
      return 1.0;
    }
    if (frozenDates.contains(key)) return kStrengthFrozenObservation;
    final amount = amounts[key];
    if (targetAmount != null &&
        targetAmount > 0 &&
        amount != null &&
        checkins.contains(key)) {
      return (amount / targetAmount).clamp(0.0, 1.0);
    }
    return 0.0;
  }

  if (kind == HabitKind.quit) {
    for (var day = start; !day.isAfter(end); day = nextDay(day)) {
      final key = formatDate(day);
      if (relapses.contains(key)) {
        update(day, 0.0, kStrengthAlphaDay);
      } else if (!neutral.contains(key)) {
        update(day, 1.0, kStrengthAlphaDay);
      }
    }
    return StrengthResult(current: 100 * s, series: series);
  }

  if (schedule.isDayBased) {
    final effectiveAnchor = anchor ?? start;
    for (var day = start; !day.isAfter(end); day = nextDay(day)) {
      if (!schedule.isDueOn(day, anchor: effectiveAnchor)) continue;
      final key = formatDate(day);
      final checked = checkins.contains(key);
      // A real check-in wins over skip/pause neutrality (streak semantics);
      // otherwise neutral days carry the score forward with no entry.
      if (!checked && neutral.contains(key)) continue;
      update(day, dayObservation(key), kStrengthAlphaDay);
    }
    return StrengthResult(current: 100 * s, series: series);
  }

  if (schedule.type == HabitScheduleType.weeklyTarget) {
    final target = schedule.targetPerWeek ?? 1;
    var week = startOfWeek(start);
    final lastWeek = startOfWeek(end);
    while (!week.isAfter(lastWeek)) {
      if (!isWeekFullyPaused(
        weekStart: week,
        habitStart: start,
        today: end,
        pausedDates: neutral,
      )) {
        var completions = 0;
        for (var offset = 0; offset < 7; offset++) {
          final day = DateTime(week.year, week.month, week.day + offset);
          if (day.isBefore(start) || day.isAfter(end)) continue;
          final key = formatDate(day);
          if (checkins.contains(key) &&
              dayMeetsGoal(key, targetAmount, amounts)) {
            completions++;
          }
        }
        // Goal met wins over frozen, mirroring the day path: a frozen
        // period that still hit its target observes 1.0, not 0.5.
        final double observation;
        if (completions >= target) {
          observation = 1.0;
        } else if (frozenDates.contains(formatDate(week))) {
          observation = kStrengthFrozenObservation;
        } else {
          observation = (completions / target).clamp(0.0, 1.0);
        }
        update(week, observation, kStrengthAlphaWeek);
      }
      week = DateTime(week.year, week.month, week.day + 7);
    }
    return StrengthResult(current: 100 * s, series: series);
  }

  // Monthly target: calendar months, frozen key = first day of the month.
  final target = schedule.targetPerMonth ?? 1;
  var month = DateTime(start.year, start.month, 1);
  final lastMonth = DateTime(end.year, end.month, 1);
  while (!month.isAfter(lastMonth)) {
    if (!isMonthFullyPaused(
      monthStart: month,
      habitStart: start,
      today: end,
      pausedDates: neutral,
    )) {
      var completions = 0;
      final days = daysInMonth(month.year, month.month);
      for (var d = 1; d <= days; d++) {
        final day = DateTime(month.year, month.month, d);
        if (day.isBefore(start) || day.isAfter(end)) continue;
        final key = formatDate(day);
        if (checkins.contains(key) &&
            dayMeetsGoal(key, targetAmount, amounts)) {
          completions++;
        }
      }
      // Goal met wins over frozen, mirroring the day path.
      final double observation;
      if (completions >= target) {
        observation = 1.0;
      } else if (frozenDates.contains(formatDate(month))) {
        observation = kStrengthFrozenObservation;
      } else {
        observation = (completions / target).clamp(0.0, 1.0);
      }
      update(month, observation, kStrengthAlphaMonth);
    }
    month = DateTime(month.year, month.month + 1, 1);
  }
  return StrengthResult(current: 100 * s, series: series);
}
