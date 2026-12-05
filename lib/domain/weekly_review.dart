import 'stats_engine.dart';

/// A compact "how was last week?" summary for the Stats dashboard.
///
/// Pure and deterministic: `today` is injected and every input is data already
/// computed by the stats engine / streak replay, so this is trivially testable.
class WeeklyReview {
  const WeeklyReview({
    required this.lastWeekTotal,
    required this.previousWeekTotal,
    required this.bestStreak,
    required this.atRisk,
  });

  /// Habit check-ins in the last *complete* ISO week.
  final int lastWeekTotal;

  /// Same, for the week before (for the comparison line).
  final int previousWeekTotal;

  /// Best streak across active habits.
  final int bestStreak;

  /// Names of habits with an active streak that have not been checked today.
  final List<String> atRisk;

  int get delta => lastWeekTotal - previousWeekTotal;
}

/// Builds a [WeeklyReview] from the existing stats aggregates.
///
/// [weeks] is oldest-first with the current (incomplete) week last, as
/// produced by `weeklySummary`. [excludedHabitIds] (quit habits) are never
/// listed as "at risk" — their streak does not come from daily check-ins.
WeeklyReview buildWeeklyReview({
  required List<WeekSummary> weeks,
  required List<LeaderboardEntry> leaderboard,
  required Set<int> checkedTodayHabitIds,
  Set<int> excludedHabitIds = const {},
}) {
  // Fully paused weeks are neutral: they are not scored as inactivity in the
  // last-week comparison (v0.7).
  final completeWeeks = weeks.length >= 2
      ? weeks
            .sublist(0, weeks.length - 1)
            .where((w) => !w.isFullyPaused)
            .toList()
      : const <WeekSummary>[];
  final lastWeek = completeWeeks.isEmpty ? null : completeWeeks.last;
  final previousWeek = completeWeeks.length < 2
      ? null
      : completeWeeks[completeWeeks.length - 2];

  final atRisk = <String>[];
  for (final entry in leaderboard) {
    if (entry.currentStreak > 0 &&
        !checkedTodayHabitIds.contains(entry.habitId) &&
        !excludedHabitIds.contains(entry.habitId)) {
      atRisk.add(entry.name);
    }
  }

  return WeeklyReview(
    lastWeekTotal: lastWeek?.total ?? 0,
    previousWeekTotal: previousWeek?.total ?? 0,
    bestStreak: leaderboard.fold(
      0,
      (max, e) => e.bestStreak > max ? e.bestStreak : max,
    ),
    atRisk: atRisk,
  );
}
