/// Pure completion-rate insights for habits and routines. No Flutter imports
/// and no database types — callers feed plain day-set snapshots, and `today`
/// is injected so tests are deterministic.
///
/// Vacation-paused days and explicitly frozen days are neutral: they are
/// excluded from the denominator rather than counted as misses. Beta/partial
/// check-ins for measurable habits do not count as completions.
library;

import 'date_utils.dart';
import 'enums.dart';
import 'habit_schedule.dart';

/// The trailing window an insight covers.
enum InsightRange {
  last30Days,
  last90Days;

  int get days => switch (this) {
    InsightRange.last30Days => 30,
    InsightRange.last90Days => 90,
  };
}

/// One habit's completion standing over an [InsightRange].
class HabitInsight {
  const HabitInsight({
    required this.completed,
    required this.tracked,
    required this.bestWeekday,
    required this.bestWeekdayRate,
    required this.relapses,
    required this.scheduleType,
    required this.kind,
    this.weekdayCompleted = _noWeekdays,
    this.weekdayTracked = _noWeekdays,
  });

  static const List<int> _noWeekdays = [0, 0, 0, 0, 0, 0, 0, 0];

  static const HabitInsight empty = HabitInsight(
    completed: 0,
    tracked: 0,
    bestWeekday: null,
    bestWeekdayRate: null,
    relapses: 0,
    scheduleType: HabitScheduleType.daily,
    kind: HabitKind.build,
  );

  /// Full completions (or clean days for quit habits).
  final int completed;

  /// Days/weeks that could have been completed after excluding neutral days.
  final int tracked;

  /// ISO weekday (1 = Mon … 7 = Sun) with the best completion rate. For
  /// weekly-target habits this is the weekday with the most check-ins; quit
  /// habits leave it null.
  final int? bestWeekday;

  /// Completion rate on [bestWeekday]. Null for weekly-target and quit habits.
  final double? bestWeekdayRate;

  /// Relapse events inside the window (quit habits only).
  final int relapses;

  final HabitScheduleType scheduleType;
  final HabitKind kind;

  /// Completed days per ISO weekday (index 1 = Monday … 7 = Sunday).
  /// Only day-based habits fill these; other insights keep zeros.
  final List<int> weekdayCompleted;

  /// Tracked days per ISO weekday (index 1 = Monday … 7 = Sunday).
  final List<int> weekdayTracked;

  double? get rate => tracked == 0 ? null : completed / tracked;

  /// Rounded percentage for display; 0 when there is no history yet.
  int get percent => rate == null ? 0 : (rate! * 100).round();

  bool get hasHistory => tracked > 0;
  bool get isWeekly => scheduleType == HabitScheduleType.weeklyTarget;
  bool get isQuit => kind == HabitKind.quit;
}

/// Computes one habit's insight from day-key snapshots.
///
/// [checkins] contains `yyyy-MM-dd` keys (presence = checked in), [amounts]
/// carries logged values for measurable habits, [pausedDates] are vacation
/// days, [frozenDates] are explicitly placed freezes, and [relapseDates] are
/// quit-habit relapse events.
HabitInsight buildHabitInsight({
  required HabitSchedule schedule,
  required HabitKind kind,
  required DateTime startDate,
  required DateTime today,
  required Set<String> checkins,
  required Set<String> pausedDates,
  required Set<String> frozenDates,
  required Set<String> relapseDates,
  required double? targetAmount,
  required Map<String, double> amounts,
  InsightRange range = InsightRange.last30Days,
  GoalMode goalMode = GoalMode.atLeast,
}) {
  final end = DateTime(today.year, today.month, today.day);
  final start = DateTime(startDate.year, startDate.month, startDate.day);
  final windowStart = DateTime(end.year, end.month, end.day - (range.days - 1));
  final first = start.isAfter(windowStart) ? start : windowStart;
  if (first.isAfter(end)) return HabitInsight.empty;

  bool isComplete(String key) {
    if (goalMode == GoalMode.atMost &&
        targetAmount != null &&
        targetAmount > 0) {
      // Elapsed due days with no log are implicit cleans; today needs a
      // logged under-limit amount to count.
      if (!checkins.contains(key)) return key != formatDate(end);
      final amount = amounts[key];
      return amount == null || amount <= targetAmount;
    }
    if (!checkins.contains(key)) return false;
    if (targetAmount == null || targetAmount <= 0) return true;
    final amount = amounts[key];
    return amount == null || amount >= targetAmount;
  }

  bool isNeutral(String key) =>
      pausedDates.contains(key) || frozenDates.contains(key);

  if (schedule.type == HabitScheduleType.weeklyTarget) {
    return _weeklyInsight(
      schedule: schedule,
      first: first,
      end: end,
      isComplete: isComplete,
      isNeutral: isNeutral,
    );
  }

  if (kind == HabitKind.quit) {
    return _quitInsight(
      first: first,
      end: end,
      pausedDates: pausedDates,
      relapseDates: relapseDates,
      scheduleType: schedule.type,
    );
  }

  return _dayInsight(
    schedule: schedule,
    kind: kind,
    first: first,
    end: end,
    isComplete: isComplete,
    isNeutral: isNeutral,
  );
}

HabitInsight _dayInsight({
  required HabitSchedule schedule,
  required HabitKind kind,
  required DateTime first,
  required DateTime end,
  required bool Function(String key) isComplete,
  required bool Function(String key) isNeutral,
}) {
  final trackedByWeekday = List<int>.filled(8, 0);
  final completedByWeekday = List<int>.filled(8, 0);
  var tracked = 0;
  var completed = 0;

  for (var day = first; !day.isAfter(end); day = nextDay(day)) {
    if (!schedule.isDueOn(day)) continue;
    final key = formatDate(day);
    if (isNeutral(key)) continue;
    tracked++;
    trackedByWeekday[day.weekday]++;
    if (isComplete(key)) {
      completed++;
      completedByWeekday[day.weekday]++;
    }
  }

  int? bestWeekday;
  var bestRate = -1.0;
  var bestTracked = 0;
  for (var weekday = 1; weekday <= 7; weekday++) {
    final den = trackedByWeekday[weekday];
    if (den == 0 || completedByWeekday[weekday] == 0) continue;
    final rate = completedByWeekday[weekday] / den;
    if (rate > bestRate || (rate == bestRate && den > bestTracked)) {
      bestWeekday = weekday;
      bestRate = rate;
      bestTracked = den;
    }
  }

  return HabitInsight(
    completed: completed,
    tracked: tracked,
    bestWeekday: bestWeekday,
    bestWeekdayRate: bestWeekday == null ? null : bestRate,
    relapses: 0,
    scheduleType: schedule.type,
    kind: kind,
    weekdayCompleted: completedByWeekday,
    weekdayTracked: trackedByWeekday,
  );
}

HabitInsight _weeklyInsight({
  required HabitSchedule schedule,
  required DateTime first,
  required DateTime end,
  required bool Function(String key) isComplete,
  required bool Function(String key) isNeutral,
}) {
  final target = schedule.targetPerWeek ?? 1;
  var tracked = 0;
  var completed = 0;
  final checkinsByWeekday = <int, int>{};

  var week = startOfWeek(first);
  final lastWeek = startOfWeek(end);
  while (!week.isAfter(lastWeek)) {
    var available = 0;
    var met = 0;
    for (var d = 0; d < 7; d++) {
      final day = DateTime(week.year, week.month, week.day + d);
      if (day.isBefore(first) || day.isAfter(end)) continue;
      final key = formatDate(day);
      if (isNeutral(key)) continue;
      available++;
      if (isComplete(key)) {
        met++;
        checkinsByWeekday[day.weekday] =
            (checkinsByWeekday[day.weekday] ?? 0) + 1;
      }
    }
    if (available > 0) {
      tracked++;
      // A shortened week by vacation/freeze needs a proportionally smaller
      // goal so time off does not punish the habit.
      if (met >= (target < available ? target : available)) completed++;
    }
    week = DateTime(week.year, week.month, week.day + 7);
  }

  return HabitInsight(
    completed: completed,
    tracked: tracked,
    bestWeekday: _mostActiveWeekday(checkinsByWeekday),
    bestWeekdayRate: null,
    relapses: 0,
    scheduleType: schedule.type,
    kind: HabitKind.build,
  );
}

int? _mostActiveWeekday(Map<int, int> counts) {
  int? best;
  var bestCount = 0;
  counts.forEach((weekday, count) {
    if (best == null ||
        count > bestCount ||
        (count == bestCount && weekday < best!)) {
      best = weekday;
      bestCount = count;
    }
  });
  return best;
}

HabitInsight _quitInsight({
  required DateTime first,
  required DateTime end,
  required Set<String> pausedDates,
  required Set<String> relapseDates,
  required HabitScheduleType scheduleType,
}) {
  var tracked = 0;
  var clean = 0;
  var relapses = 0;
  for (var day = first; !day.isAfter(end); day = nextDay(day)) {
    final key = formatDate(day);
    if (pausedDates.contains(key)) continue;
    tracked++;
    if (relapseDates.contains(key)) {
      relapses++;
    } else {
      clean++;
    }
  }
  return HabitInsight(
    completed: clean,
    tracked: tracked,
    bestWeekday: null,
    bestWeekdayRate: null,
    relapses: relapses,
    scheduleType: scheduleType,
    kind: HabitKind.quit,
  );
}

/// The median local completion hour over timestamped check-ins, or null when
/// fewer than [minSamples] timestamps exist (too little signal to suggest a
/// reminder time). Pure; callers pass local times (converted as needed).
int? usualCompletionHour(List<DateTime> completedAt, {int minSamples = 5}) {
  if (completedAt.length < minSamples) return null;
  final hours = completedAt.map((d) => d.toLocal().hour).toList()..sort();
  return hours[hours.length ~/ 2];
}

/// Mean of the recorded moods (1–5), ignoring nulls; null when none recorded.
double? averageMood(List<int?> moods) {
  var sum = 0;
  var count = 0;
  for (final mood in moods) {
    if (mood != null) {
      sum += mood;
      count++;
    }
  }
  return count == 0 ? null : sum / count;
}

/// One day with a recorded mood, plus that day's completion counts: [done]
/// check-ins over [due] scheduled habits.
class MoodDay {
  const MoodDay({
    required this.date,
    required this.mood,
    required this.done,
    required this.due,
  });

  final DateTime date;

  /// Recorded mood 1–5 (the day's mean, rounded, when several were logged).
  final int mood;

  /// Check-ins that day.
  final int done;

  /// Habits scheduled that day, neutral days excluded.
  final int due;
}

/// Completion over the mood days that fell in one mood band.
class MoodBucketStat {
  const MoodBucketStat({
    required this.minMood,
    required this.maxMood,
    required this.days,
    required this.done,
    required this.due,
  });

  final int minMood;
  final int maxMood;

  /// Mood days in this band.
  final int days;
  final int done;
  final int due;

  /// Completion on the band's days; null when nothing was due.
  double? get rate => due == 0 ? null : done / due;
}

/// How mood lines up with completion over a set of mood-carrying days.
class MoodInsight {
  const MoodInsight({
    required this.days,
    required this.average,
    required this.buckets,
    required this.trend,
    this.minimumDays = 5,
  });

  /// Days with a recorded mood.
  final int days;

  /// Mean recorded mood (1–5), or null without mood days.
  final double? average;

  /// Completion split into the 1–2, 3 and 4–5 mood bands, in that order.
  final List<MoodBucketStat> buckets;

  /// Mean mood per ISO week (Monday, `yyyy-MM-dd`), oldest first.
  final List<({String weekStart, double average})> trend;

  /// Mood days needed before the split is worth showing.
  final int minimumDays;

  bool get hasEnoughData => days >= minimumDays;
}

/// Correlates recorded mood with completion. [days] carries one entry per day
/// that has a mood-carrying check-in, with that day's check-ins
/// ([MoodDay.done]) and scheduled habits ([MoodDay.due]); unchecked days
/// cannot appear because mood is only recorded alongside a check-in.
MoodInsight buildMoodInsight(List<MoodDay> days, {int minimumDays = 5}) {
  final byWeek = <DateTime, List<int>>{};
  for (final day in days) {
    (byWeek[startOfWeek(day.date)] ??= <int>[]).add(day.mood);
  }
  final weeks = byWeek.keys.toList()..sort();
  return MoodInsight(
    days: days.length,
    average: averageMood([for (final day in days) day.mood]),
    buckets: [
      for (final band in const [(1, 2), (3, 3), (4, 5)])
        _moodBucket(days, band.$1, band.$2),
    ],
    trend: [
      for (final week in weeks)
        (
          weekStart: formatDate(week),
          average: averageMood(<int?>[...byWeek[week]!])!,
        ),
    ],
    minimumDays: minimumDays,
  );
}

MoodBucketStat _moodBucket(List<MoodDay> days, int minMood, int maxMood) {
  var count = 0;
  var done = 0;
  var due = 0;
  for (final day in days) {
    if (day.mood < minMood || day.mood > maxMood) continue;
    count++;
    done += day.done;
    due += day.due;
  }
  return MoodBucketStat(
    minMood: minMood,
    maxMood: maxMood,
    days: count,
    done: done,
    due: due,
  );
}

/// One routine's aggregate completion standing. Null [key] means Unrouted.
class RoutineInsight {
  const RoutineInsight({
    required this.key,
    required this.name,
    required this.habitCount,
    required this.completed,
    required this.tracked,
  });

  final int? key;
  final String name;
  final int habitCount;
  final int completed;
  final int tracked;

  double? get rate => tracked == 0 ? null : completed / tracked;
  int get percent => rate == null ? 0 : (rate! * 100).round();
}

class _Accumulator {
  _Accumulator(this.name);

  final String name;
  int habitCount = 0;
  int completed = 0;
  int tracked = 0;
}

/// Groups per-habit insights into weighted routine averages, sorted by rate
/// descending (groups without history last, then by name). [labels] must
/// include a null key when unrouted habits are present.
List<RoutineInsight> buildRoutineInsights({
  required Map<int?, String> labels,
  required Iterable<({int? routineId, HabitInsight insight})> habits,
}) {
  final groups = <int?, _Accumulator>{};
  for (final habit in habits) {
    final acc = groups.putIfAbsent(
      habit.routineId,
      () => _Accumulator(labels[habit.routineId] ?? ''),
    );
    acc.habitCount++;
    acc.completed += habit.insight.completed;
    acc.tracked += habit.insight.tracked;
  }

  final result = [
    for (final entry in groups.entries)
      RoutineInsight(
        key: entry.key,
        name: entry.value.name,
        habitCount: entry.value.habitCount,
        completed: entry.value.completed,
        tracked: entry.value.tracked,
      ),
  ];
  result.sort((a, b) {
    final ar = a.rate;
    final br = b.rate;
    if (ar == null && br == null) return a.name.compareTo(b.name);
    if (ar == null) return 1;
    if (br == null) return -1;
    final c = br.compareTo(ar);
    return c != 0 ? c : a.name.compareTo(b.name);
  });
  return result;
}

/// Streak lengths that earn a trophy (design decisions, not published values).
const List<int> trophyThresholds = [7, 14, 28, 60, 100, 180, 365];

/// Every trophy threshold at or below [bestStreak], ascending.
List<int> earnedTrophies(int bestStreak) => [
  for (final threshold in trophyThresholds)
    if (bestStreak >= threshold) threshold,
];

/// A due-today, not-yet-done habit considered for streak-risk surfacing.
class StreakRiskCandidate {
  const StreakRiskCandidate({
    required this.habitId,
    required this.name,
    required this.currentStreak,
    required this.usualHour,
  });

  final int habitId;
  final String name;
  final int currentStreak;

  /// Median usual completion hour (local), or null when unknown.
  final int? usualHour;
}

/// A habit whose streak is plausibly at risk tonight: it has a streak to
/// lose and the clock is well past its usual completion time.
class StreakRisk {
  const StreakRisk({
    required this.habitId,
    required this.name,
    required this.currentStreak,
    required this.usualHour,
    required this.hoursOverdue,
  });

  final int habitId;
  final String name;
  final int currentStreak;
  final int usualHour;

  /// Whole hours past the usual completion hour (≥2 by construction).
  final int hoursOverdue;
}

/// Filters [candidates] (already due today and not done) to those at risk:
/// current streak > 0, a known usual hour, and at least 2 hours past it
/// (the first hour is grace — design decision, not a published value).
/// Sorted most-overdue first, then by name.
List<StreakRisk> computeStreakRisks({
  required DateTime now,
  required List<StreakRiskCandidate> candidates,
}) {
  final risks = <StreakRisk>[];
  for (final c in candidates) {
    final usual = c.usualHour;
    if (c.currentStreak <= 0 || usual == null) continue;
    final overdue = now.hour - usual;
    if (overdue < 2) continue;
    risks.add(
      StreakRisk(
        habitId: c.habitId,
        name: c.name,
        currentStreak: c.currentStreak,
        usualHour: usual,
        hoursOverdue: overdue,
      ),
    );
  }
  risks.sort((a, b) {
    final byOverdue = b.hoursOverdue.compareTo(a.hoursOverdue);
    return byOverdue != 0 ? byOverdue : a.name.compareTo(b.name);
  });
  return risks;
}

/// How much more likely this habit is done on days its partner is also done:
/// P(own | partner done) − P(own) over mutually due days.
class PartnerLift {
  const PartnerLift({required this.lift});

  /// −1..1 probability difference.
  final double lift;
}

/// Computes [PartnerLift] over [dueDays] (both habits' scheduled days in the
/// window). Returns null with too little signal: fewer than 10 due days or
/// fewer than 5 partner-done due days.
PartnerLift? completionPartnerLift({
  required Set<String> ownDone,
  required Set<String> partnerDone,
  required Set<String> dueDays,
}) {
  if (dueDays.length < 10) return null;
  final partnerDue = dueDays.intersection(partnerDone);
  if (partnerDue.length < 5) return null;
  final ownDue = dueDays.intersection(ownDone);
  final pOwn = ownDue.length / dueDays.length;
  final pOwnGivenPartner =
      ownDue.intersection(partnerDue).length / partnerDue.length;
  return PartnerLift(lift: pOwnGivenPartner - pOwn);
}

/// One weekday's aggregated completion across habits.
class WeekdayCompletion {
  const WeekdayCompletion({
    required this.weekday,
    required this.completed,
    required this.tracked,
  });

  /// ISO weekday, 1 = Monday … 7 = Sunday.
  final int weekday;
  final int completed;
  final int tracked;

  double? get rate => tracked == 0 ? null : completed / tracked;
}

/// Sums per-weekday tracked/completed days across [insights], Monday first.
List<WeekdayCompletion> aggregateWeekdays(Iterable<HabitInsight> insights) {
  final completed = List<int>.filled(8, 0);
  final tracked = List<int>.filled(8, 0);
  for (final insight in insights) {
    for (var weekday = 1; weekday <= 7; weekday++) {
      if (weekday < insight.weekdayCompleted.length) {
        completed[weekday] += insight.weekdayCompleted[weekday];
      }
      if (weekday < insight.weekdayTracked.length) {
        tracked[weekday] += insight.weekdayTracked[weekday];
      }
    }
  }
  return [
    for (var weekday = 1; weekday <= 7; weekday++)
      WeekdayCompletion(
        weekday: weekday,
        completed: completed[weekday],
        tracked: tracked[weekday],
      ),
  ];
}

/// Overall completion across [insights], weighted by tracked days so a habit
/// with a long history counts more than a brand-new one. Null without history.
double? overallConsistency(Iterable<HabitInsight> insights) {
  var completed = 0;
  var tracked = 0;
  for (final insight in insights) {
    completed += insight.completed;
    tracked += insight.tracked;
  }
  return tracked == 0 ? null : completed / tracked;
}
