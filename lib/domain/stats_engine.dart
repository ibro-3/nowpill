import 'date_utils.dart';

/// Pure statistics computation for the Stats dashboard. No Flutter imports —
/// this is testable Dart. All inputs are plain data; "today" is injected so
/// tests are deterministic.

/// Completions on a single calendar day.
class DayCount {
  const DayCount({required this.day, required this.habitCheckins});

  /// Date-only local day.
  final DateTime day;
  final int habitCheckins;

  int get total => habitCheckins;
}

/// Builds the last [days] calendar days ending at [today] (oldest first).
///
/// [checkinsByDay] maps `yyyy-MM-dd` → habit check-in count. Missing days
/// count as zero.
List<DayCount> dailyTrend({
  required DateTime today,
  required Map<String, int> checkinsByDay,
  int days = 30,
}) {
  final end = DateTime(today.year, today.month, today.day);
  final result = <DayCount>[];
  for (var i = days - 1; i >= 0; i--) {
    final day = DateTime(end.year, end.month, end.day - i);
    final key = formatDate(day);
    result.add(DayCount(day: day, habitCheckins: checkinsByDay[key] ?? 0));
  }
  return result;
}

/// Completions within one ISO week (Monday-start).
class WeekSummary {
  const WeekSummary({
    required this.weekStart,
    required this.habitCheckins,
    this.pausedDays = 0,
  });

  /// The Monday of the week.
  final DateTime weekStart;
  final int habitCheckins;

  /// Days inside a planned vacation (schema v7). A fully paused week is
  ///excluded from the weekly review so time off is not scored as inactivity.
  final int pausedDays;

  bool get isFullyPaused => pausedDays >= 7;

  int get total => habitCheckins;
}

/// Builds the last [weeks] ISO weeks ending with the week containing [today]
/// (oldest first).
List<WeekSummary> weeklySummary({
  required DateTime today,
  required Map<String, int> checkinsByDay,
  Set<String> pausedDates = const {},
  int weeks = 8,
}) {
  final currentWeek = startOfWeek(today);
  final result = <WeekSummary>[];
  for (var i = weeks - 1; i >= 0; i--) {
    final week = DateTime(
      currentWeek.year,
      currentWeek.month,
      currentWeek.day - i * 7,
    );
    var checkins = 0;
    var paused = 0;
    for (var d = 0; d < 7; d++) {
      final key = formatDate(DateTime(week.year, week.month, week.day + d));
      checkins += checkinsByDay[key] ?? 0;
      if (pausedDates.contains(key)) paused++;
    }
    result.add(
      WeekSummary(weekStart: week, habitCheckins: checkins, pausedDays: paused),
    );
  }
  return result;
}

/// A habit's standing on the streak leaderboard.
class LeaderboardEntry {
  const LeaderboardEntry({
    required this.habitId,
    required this.name,
    required this.iconKey,
    required this.color,
    required this.currentStreak,
    required this.bestStreak,
    required this.isWeekly,
  });

  final int habitId;
  final String name;
  final String iconKey;

  /// ARGB color value.
  final int color;
  final int currentStreak;
  final int bestStreak;

  /// Weekly-target habits count weeks, not days (shown as "N wk").
  final bool isWeekly;
}

/// Sorts habits for the leaderboard: current streak descending, then best
/// streak descending, then name. The caller supplies already-replayed streaks.
List<LeaderboardEntry> rankLeaderboard(List<LeaderboardEntry> entries) {
  final sorted = List.of(entries);
  sorted.sort((a, b) {
    final c = b.currentStreak.compareTo(a.currentStreak);
    if (c != 0) return c;
    final best = b.bestStreak.compareTo(a.bestStreak);
    if (best != 0) return best;
    return a.name.compareTo(b.name);
  });
  return sorted;
}

/// One day's completion across habits for the year activity map.
class ActivityDay {
  const ActivityDay({required this.day, required this.done, required this.due});

  final DateTime day;
  final int done;
  final int due;

  bool get hasDue => due > 0;

  /// Completed share of due habits, clamped (check-ins on non-due days count).
  double? get rate => due == 0 ? null : (done / due).clamp(0.0, 1.0);
}

/// One Monday-start week column of the year activity map.
class YearActivityWeek {
  const YearActivityWeek({required this.monday, required this.days});

  final DateTime monday;

  /// Monday…Sunday, in order.
  final List<ActivityDay> days;
}

/// Aggregates a trailing year of per-day done/due counts into [weeks]
/// Monday-start weeks ending with the week containing [today].
///
/// Pure: the caller resolves schedules, vacations and check-ins into plain
/// maps; the widget only renders the result.
List<YearActivityWeek> yearActivityWeeks({
  required DateTime today,
  required Map<String, int> doneByDay,
  required Map<String, int> dueByDay,
  int weeks = 53,
}) {
  final t = DateTime(today.year, today.month, today.day);
  final lastMonday = startOfWeek(t);
  final firstMonday = DateTime(
    lastMonday.year,
    lastMonday.month,
    lastMonday.day - (weeks - 1) * 7,
  );
  return List.generate(weeks, (i) {
    final monday = DateTime(
      firstMonday.year,
      firstMonday.month,
      firstMonday.day + i * 7,
    );
    return YearActivityWeek(
      monday: monday,
      days: List.generate(7, (d) {
        final day = DateTime(monday.year, monday.month, monday.day + d);
        final key = formatDate(day);
        return ActivityDay(
          day: day,
          done: doneByDay[key] ?? 0,
          due: dueByDay[key] ?? 0,
        );
      }),
    );
  });
}
