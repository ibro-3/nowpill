import 'date_utils.dart';
import 'enums.dart';
import 'habit_schedule.dart';
import 'streak_engine.dart';
import 'vacation.dart';

/// The derived habit-strength score for a habit, replayed purely from its
/// check-in history — like streaks, never a stored mutable counter, so
/// backfilling a past day automatically rebuilds the score it deserves.
///
/// Model (design decisions, pinned by `habit_score_test.dart`):
/// * A goal-met scheduled day moves the score toward 100:
///   `score += (100 - score) * scoreCompletionGain`.
/// * A fully-elapsed missed scheduled day decays it: `score *= scoreMissDecay`.
/// * Today-not-yet-checked, unscheduled days, vacation-paused days and
///   frozen days are neutral — they neither gain nor decay.
/// * Weekly-target habits are scored per Monday-start week: a met week gains
///   with [scoreWeekGain], an elapsed unmet week decays by
///   [scoreWeekMissDecay]; the current unmet week is neutral and individual
///   off-days never decay.
/// * Quit habits gain on clean days and decay hard on a relapse
///   ([scoreRelapseDecay]); paused days are neutral.
///
/// Inspired by Loop Habit Tracer's strength score; the constants are ours,
/// not published values.
class HabitScoreResult {
  const HabitScoreResult({
    required this.score,
    required this.scoredDays,
    required this.completedDays,
  });

  /// Strength in 0…100.
  final double score;

  /// Days (or weeks, for weekly-target habits) that moved the score.
  final int scoredDays;

  /// Goal-met completions counted (check-in days; clean days for quit).
  final int completedDays;

  static const HabitScoreResult empty = HabitScoreResult(
    score: 0,
    scoredDays: 0,
    completedDays: 0,
  );
}

/// Fraction of the remaining distance to 100 gained per completion.
const double scoreCompletionGain = 0.22;

/// Multiplier applied per elapsed missed scheduled day.
const double scoreMissDecay = 0.82;

/// Fraction of the remaining distance to 100 gained per met week.
const double scoreWeekGain = 0.35;

/// Multiplier applied per elapsed unmet week.
const double scoreWeekMissDecay = 0.75;

/// Multiplier applied on a quit-habit relapse day.
const double scoreRelapseDecay = 0.45;

/// Replays [checkins] (`yyyy-MM-dd` set) into a habit score as of [today].
/// Mirrors `replayStreak`'s inputs so providers can feed both engines the
/// same data; [frozenDates] should be the streak result's frozen set.
HabitScoreResult replayHabitScore({
  required HabitSchedule schedule,
  required Set<String> checkins,
  required DateTime today,
  required DateTime startDate,
  double? targetAmount,
  Map<String, double> amounts = const {},
  Set<String> pausedDates = const {},
  Set<String> frozenDates = const {},
  HabitKind kind = HabitKind.build,
  Set<String> relapses = const {},
  GoalMode goalMode = GoalMode.atLeast,
}) {
  final startDay = dateOnly(startDate);
  final end = dateOnly(today);
  if (end.isBefore(startDay)) return HabitScoreResult.empty;

  if (kind == HabitKind.quit) {
    return _scoreQuit(
      today: end,
      startDate: startDay,
      relapses: relapses,
      pausedDates: pausedDates,
    );
  }
  if (schedule.isDayBased) {
    return _scoreDayBased(
      schedule: schedule,
      checkins: checkins,
      today: end,
      startDate: startDay,
      targetAmount: targetAmount,
      amounts: amounts,
      pausedDates: pausedDates,
      frozenDates: frozenDates,
      goalMode: goalMode,
    );
  }
  return _scoreWeeklyTarget(
    schedule: schedule,
    checkins: checkins,
    today: end,
    startDate: startDay,
    targetAmount: targetAmount,
    amounts: amounts,
    pausedDates: pausedDates,
    goalMode: goalMode,
  );
}

double _gain(double score, double amount) =>
    (score + (100 - score) * amount).clamp(0.0, 100.0);

HabitScoreResult _scoreDayBased({
  required HabitSchedule schedule,
  required Set<String> checkins,
  required DateTime today,
  required DateTime startDate,
  required double? targetAmount,
  required Map<String, double> amounts,
  required Set<String> pausedDates,
  required Set<String> frozenDates,
  required GoalMode goalMode,
}) {
  var score = 0.0;
  var scored = 0;
  var completed = 0;

  var day = startDate;
  while (!day.isAfter(today)) {
    final key = formatDate(day);
    final isToday = daysBetween(day, today) == 0;
    // atMost: elapsed due unlogged days are implicit cleans (see streak).
    final implicitClean =
        goalMode == GoalMode.atMost &&
        targetAmount != null &&
        schedule.isDueOn(day) &&
        !isToday &&
        !pausedDates.contains(key) &&
        !frozenDates.contains(key);
    final met = implicitClean
        ? dayMeetsGoal(key, targetAmount, amounts, goalMode: goalMode)
        : checkins.contains(key) &&
              dayMeetsGoal(key, targetAmount, amounts, goalMode: goalMode);
    if (met) {
      score = _gain(score, scoreCompletionGain);
      scored++;
      completed++;
    } else if (!isToday &&
        schedule.isDueOn(day) &&
        !pausedDates.contains(key) &&
        !frozenDates.contains(key)) {
      score = (score * scoreMissDecay).clamp(0.0, 100.0);
      scored++;
    }
    // Unscheduled, paused, frozen and today-pending days are neutral.
    day = nextDay(day);
  }

  return HabitScoreResult(
    score: score,
    scoredDays: scored,
    completedDays: completed,
  );
}

HabitScoreResult _scoreWeeklyTarget({
  required HabitSchedule schedule,
  required Set<String> checkins,
  required DateTime today,
  required DateTime startDate,
  required double? targetAmount,
  required Map<String, double> amounts,
  required Set<String> pausedDates,
  required GoalMode goalMode,
}) {
  final target = schedule.targetPerWeek ?? 1;
  final perWeek = <DateTime, int>{};
  var completed = 0;
  for (final key in checkins) {
    final day = parseDate(key);
    if (day.isBefore(startDate) || day.isAfter(today)) continue;
    if (!dayMeetsGoal(key, targetAmount, amounts, goalMode: goalMode)) {
      continue;
    }
    completed++;
    final week = startOfWeek(day);
    perWeek[week] = (perWeek[week] ?? 0) + 1;
  }

  var score = 0.0;
  var scored = 0;
  var week = startOfWeek(startDate);
  final currentWeek = startOfWeek(today);
  while (!week.isAfter(currentWeek)) {
    final met = (perWeek[week] ?? 0) >= target;
    final isCurrent = daysBetween(week, currentWeek) == 0;
    if (met) {
      score = _gain(score, scoreWeekGain);
      scored++;
    } else if (!isCurrent &&
        !isWeekFullyPaused(
          weekStart: week,
          habitStart: startDate,
          today: today,
          pausedDates: pausedDates,
        )) {
      score = (score * scoreWeekMissDecay).clamp(0.0, 100.0);
      scored++;
    }
    week = startOfWeek(DateTime(week.year, week.month, week.day + 7));
  }

  return HabitScoreResult(
    score: score,
    scoredDays: scored,
    completedDays: completed,
  );
}

HabitScoreResult _scoreQuit({
  required DateTime today,
  required DateTime startDate,
  required Set<String> relapses,
  required Set<String> pausedDates,
}) {
  var score = 0.0;
  var scored = 0;
  var clean = 0;

  var day = startDate;
  while (!day.isAfter(today)) {
    final key = formatDate(day);
    if (pausedDates.contains(key)) {
      // Neutral, exactly like the streak engine.
    } else if (relapses.contains(key)) {
      score = (score * scoreRelapseDecay).clamp(0.0, 100.0);
      scored++;
    } else {
      score = _gain(score, scoreCompletionGain);
      scored++;
      clean++;
    }
    day = nextDay(day);
  }

  return HabitScoreResult(
    score: score,
    scoredDays: scored,
    completedDays: clean,
  );
}
