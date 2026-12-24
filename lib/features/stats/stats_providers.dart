import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/logged_async_value.dart';
import '../../core/time/now_provider.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/daily_notes_repository.dart';
import '../../data/habit_schedules.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../domain/insights_engine.dart';
import '../../domain/stats_engine.dart';
import '../../domain/streak_engine.dart';
import '../../domain/weekly_review.dart';
import '../habits/habit_providers.dart';
import '../journal/daily_note_providers.dart';
import '../today/today_view_model.dart';
import 'stats_view_model.dart';

// Drift-typed providers are hand-written (riverpod_generator cannot resolve
// Drift part-file row classes). See doc/m3e_spike_decision.md.

/// Session-only range shared by the Stats trend and insight cards.
final statsRangeProvider = NotifierProvider<StatsRangeNotifier, InsightRange>(
  StatsRangeNotifier.new,
);

class StatsRangeNotifier extends Notifier<InsightRange> {
  @override
  InsightRange build() => InsightRange.last30Days;

  void set(InsightRange value) => state = value;
}

/// Aggregated current-year figures for the shareable year card.
typedef YearShareData = ({
  int year,
  int checkins,
  int bestStreak,
  int habits,
  Set<String> activeDays,
});

/// This calendar year's check-ins, active days, and best streak across
/// active habits — everything the share card renders, derived live.
final yearShareDataProvider = Provider<YearShareData>((ref) {
  final habits = ref.watch(activeHabitsProvider).loggedValue ?? const <Habit>[];
  final checkins =
      ref.watch(allCheckinsProvider).loggedValue ?? const <HabitCheckin>[];
  final year = ref.watch(nowProvider).year;
  final prefix = '$year-';
  final inYear = [
    for (final c in checkins)
      if (c.date.startsWith(prefix)) c,
  ];
  var best = 0;
  for (final habit in habits) {
    final streak = ref.watch(habitStreakProvider(habit.id)).bestStreak;
    if (streak > best) best = streak;
  }
  return (
    year: year,
    checkins: inYear.length,
    bestStreak: best,
    habits: habits.length,
    activeDays: {for (final c in inYear) c.date},
  );
});

/// Habits due today, not yet done, whose streak is plausibly at risk:
/// well past their usual completion hour with a streak to lose.
final streakRisksProvider = Provider<List<StreakRisk>>((ref) {
  final habits = ref.watch(activeHabitsProvider).loggedValue ?? const <Habit>[];
  final checkins =
      ref.watch(allCheckinsProvider).loggedValue ?? const <HabitCheckin>[];
  final pausedIds = ref.watch(pausedTodayHabitIdsProvider);
  // Time-of-day logic ("well past the usual hour"), so this must not use the
  // midnight-cached nowProvider: it would freeze the hour at app start.
  final now = DateTime.now();
  final vm = computeTodayViewModel(
    habits: habits,
    checkins: checkins,
    now: now,
    pausedHabitIds: pausedIds,
  );
  return computeStreakRisks(
    now: now,
    candidates: [
      for (final item in vm.habits)
        if (!item.checkedToday)
          StreakRiskCandidate(
            habitId: item.habit.id,
            name: item.habit.name,
            currentStreak: ref
                .watch(habitStreakProvider(item.habit.id))
                .currentStreak,
            usualHour: ref.watch(habitUsualHourProvider(item.habit.id)),
          ),
    ],
  );
});

/// The Stats dashboard's derived view model: 30-day trend, weekly summary,
/// and streak leaderboard — all reactive.
final statsViewModelProvider = Provider<StatsViewModel>((ref) {
  final habits = ref.watch(activeHabitsProvider).loggedValue ?? const <Habit>[];
  final checkins =
      ref.watch(allCheckinsProvider).loggedValue ?? const <HabitCheckin>[];
  final relapses =
      ref.watch(allRelapsesProvider).loggedValue ?? const <HabitRelapse>[];
  final routines =
      ref.watch(allRoutinesProvider).loggedValue ?? const <Routine>[];
  final range = ref.watch(statsRangeProvider);

  final now = ref.watch(nowProvider);

  // Per-day completion counts.
  final checkinsByDay = <String, int>{};
  for (final c in checkins) {
    checkinsByDay[c.date] = (checkinsByDay[c.date] ?? 0) + 1;
  }
  // Leaderboard: replay each active habit's streak from its check-ins.
  final checkinsByHabit = <int, Set<String>>{};
  final amountsByHabit = <int, Map<String, double>>{};
  for (final c in checkins) {
    (checkinsByHabit[c.habitId] ??= <String>{}).add(c.date);
    if (c.amount != null) {
      (amountsByHabit[c.habitId] ??= <String, double>{})[c.date] = c.amount!;
    }
  }
  final relapsesByHabit = <int, Set<String>>{};
  for (final r in relapses) {
    (relapsesByHabit[r.habitId] ??= <String>{}).add(r.date);
  }

  final entries = <LeaderboardEntry>[];
  final quitHabitIds = <int>{};
  final allPausedDates = <String>{};
  final pausedByHabit = <int, Set<String>>{};
  var bestOverall = 0;
  for (final habit in habits) {
    if (habit.kind == HabitKind.quit) quitHabitIds.add(habit.id);
    final schedule = habit.schedule;
    final pausedForHabit = ref.watch(
      neutralDaysProvider((
        start: habit.createdAt.toLocal(),
        habitUuid: habit.uuid,
        routineUuid: habit.routineUuid,
      )),
    );
    final streak = replayStreak(
      schedule: schedule,
      checkins: checkinsByHabit[habit.id] ?? const <String>{},
      today: now,
      startDate: habit.createdAt.toLocal(),
      targetAmount: habit.targetAmount,
      amounts: amountsByHabit[habit.id] ?? const <String, double>{},
      kind: habit.kind,
      relapses: relapsesByHabit[habit.id] ?? const <String>{},
      pausedDates: pausedForHabit,
      goalMode: habit.goalMode,
    );
    allPausedDates.addAll(pausedForHabit);
    pausedByHabit[habit.id] = pausedForHabit;
    if (streak.bestStreak > bestOverall) bestOverall = streak.bestStreak;
    entries.add(
      LeaderboardEntry(
        habitId: habit.id,
        name: habit.name,
        iconKey: habit.iconKey,
        color: habit.color,
        currentStreak: streak.currentStreak,
        bestStreak: streak.bestStreak,
        isWeekly: !schedule.isDayBased,
      ),
    );
  }

  final weeks = weeklySummary(
    today: now,
    checkinsByDay: checkinsByDay,
    pausedDates: allPausedDates,
  );
  final todayKey = formatDate(now);
  final checkedTodayHabitIds = {
    for (final c in checkins)
      if (c.date == todayKey) c.habitId,
  };
  // A vacation day is neutral: paused habits are not "at risk" for skipping it.
  final pausedTodayIds = ref.watch(pausedTodayHabitIdsProvider);
  final review = buildWeeklyReview(
    weeks: weeks,
    leaderboard: entries,
    checkedTodayHabitIds: checkedTodayHabitIds,
    excludedHabitIds: {...quitHabitIds, ...pausedTodayIds},
  );

  // Completion insights reuse each habit's already-resolved paused days so
  // vacations and freezes are treated identically to the streak engine.
  final insights = <int, HabitInsight>{};
  final completion = <HabitCompletionEntry>[];
  for (final habit in habits) {
    final freezes =
        ref.watch(habitFreezesProvider(habit.id)).loggedValue ??
        const <HabitFreeze>[];
    final insight = buildHabitInsight(
      schedule: habit.schedule,
      kind: habit.kind,
      startDate: habit.createdAt.toLocal(),
      today: now,
      checkins: checkinsByHabit[habit.id] ?? const <String>{},
      pausedDates: pausedByHabit[habit.id] ?? const <String>{},
      goalMode: habit.goalMode,
      frozenDates: {for (final f in freezes) f.date},
      relapseDates: relapsesByHabit[habit.id] ?? const <String>{},
      targetAmount: habit.targetAmount,
      amounts: amountsByHabit[habit.id] ?? const <String, double>{},
      range: range,
    );
    insights[habit.id] = insight;
    completion.add(
      HabitCompletionEntry(
        habitId: habit.id,
        name: habit.name,
        iconKey: habit.iconKey,
        color: habit.color,
        insight: insight,
      ),
    );
  }
  completion.sort((a, b) {
    final ar = a.insight.rate;
    final br = b.insight.rate;
    if (ar == null && br == null) return a.name.compareTo(b.name);
    if (ar == null) return 1;
    if (br == null) return -1;
    final c = br.compareTo(ar);
    return c != 0 ? c : a.name.compareTo(b.name);
  });

  final routineInsights = buildRoutineInsights(
    labels: {
      for (final routine in routines) routine.id: routine.name,
      null: '',
    },
    habits: [
      for (final habit in habits)
        (routineId: habit.routineId, insight: insights[habit.id]!),
    ],
  );

  return StatsViewModel(
    range: range,
    habitCompletion: completion,
    routineCompletion: routineInsights,
    trend: dailyTrend(
      today: now,
      checkinsByDay: checkinsByDay,
      days: range.days,
    ),
    weeks: weeks,
    leaderboard: rankLeaderboard(entries),
    totalCheckins: checkins.length,
    activeHabits: habits.length,
    bestStreakOverall: bestOverall,
    review: review,
  );
});

/// Cross-habit activity for the year heatmap: check-ins over the habits due
/// that day, honoring schedules and vacations.
///
/// Due days are resolved per habit from its schedule and neutral days, quit
/// habits are left out (they have no check-ins), and only active habits count
/// toward the day's total.
final yearActivityProvider = Provider<List<YearActivityWeek>>((ref) {
  final habits = ref.watch(activeHabitsProvider).loggedValue ?? const <Habit>[];
  final checkins =
      ref.watch(allCheckinsProvider).loggedValue ?? const <HabitCheckin>[];
  final now = ref.watch(nowProvider);
  final activeIds = {for (final habit in habits) habit.id};

  final doneByDay = <String, int>{};
  for (final checkin in checkins) {
    if (!activeIds.contains(checkin.habitId)) continue;
    doneByDay[checkin.date] = (doneByDay[checkin.date] ?? 0) + 1;
  }

  final dueByDay = <String, int>{};
  final firstDay = DateTime(now.year, now.month, now.day - 53 * 7);
  for (final habit in habits) {
    if (habit.kind == HabitKind.quit) continue;
    final schedule = habit.schedule;
    final paused = ref.watch(
      neutralDaysProvider((
        start: habit.createdAt.toLocal(),
        habitUuid: habit.uuid,
        routineUuid: habit.routineUuid,
      )),
    );
    var day = dateOnly(habit.createdAt.toLocal());
    if (day.isBefore(firstDay)) day = firstDay;
    for (; !day.isAfter(now); day = nextDay(day)) {
      if (!schedule.isDueOn(day)) continue;
      final key = formatDate(day);
      if (paused.contains(key)) continue;
      dueByDay[key] = (dueByDay[key] ?? 0) + 1;
    }
  }

  return yearActivityWeeks(
    today: now,
    doneByDay: doneByDay,
    dueByDay: dueByDay,
  );
});

/// How completion splits across mood bands over the current Stats range.
///
/// One [MoodDay] per day with a mood-carrying check-in (the day's mood is the
/// mean of the recorded moods, rounded): [MoodDay.done] is that day's
/// check-ins and [MoodDay.due] the active, non-quit habits scheduled that day
/// minus neutral days. Mood comes from check-ins or a standalone daily entry
/// (which wins on days where both exist).
final moodInsightProvider = Provider<MoodInsight>((ref) {
  final habits = ref.watch(activeHabitsProvider).loggedValue ?? const <Habit>[];
  final checkins =
      ref.watch(allCheckinsProvider).loggedValue ?? const <HabitCheckin>[];
  final range = ref.watch(statsRangeProvider);
  final today = dateOnly(ref.watch(nowProvider));
  final windowStart = DateTime(
    today.year,
    today.month,
    today.day - (range.days - 1),
  );
  final windowStartKey = formatDate(windowStart);
  final todayKey = formatDate(today);
  final activeIds = {for (final habit in habits) habit.id};

  final doneByDay = <String, int>{};
  final moodsByDay = <String, List<int>>{};
  for (final checkin in checkins) {
    if (!activeIds.contains(checkin.habitId)) continue;
    if (checkin.date.compareTo(windowStartKey) < 0 ||
        checkin.date.compareTo(todayKey) > 0) {
      continue;
    }
    doneByDay[checkin.date] = (doneByDay[checkin.date] ?? 0) + 1;
    final mood = checkin.mood;
    if (mood != null) (moodsByDay[checkin.date] ??= <int>[]).add(mood);
  }

  final dueByDay = <String, int>{};
  for (final habit in habits) {
    if (habit.kind == HabitKind.quit) continue;
    final schedule = habit.schedule;
    final neutral = ref.watch(
      neutralDaysProvider((
        start: habit.createdAt.toLocal(),
        habitUuid: habit.uuid,
        routineUuid: habit.routineUuid,
      )),
    );
    var day = dateOnly(habit.createdAt.toLocal());
    if (day.isBefore(windowStart)) day = windowStart;
    for (; !day.isAfter(today); day = nextDay(day)) {
      if (!schedule.isDueOn(day)) continue;
      final key = formatDate(day);
      if (neutral.contains(key)) continue;
      dueByDay[key] = (dueByDay[key] ?? 0) + 1;
    }
  }

  // Standalone daily entries carry an explicit mood for the day and override
  // any check-in mood captured on that same day.
  final dailyNotes =
      ref.watch(dailyNotesSnapshotProvider).loggedValue ?? const <DailyNote>[];
  for (final note in dailyNotes) {
    final mood = note.mood;
    if (mood == null) continue;
    if (note.date.compareTo(windowStartKey) < 0 ||
        note.date.compareTo(todayKey) > 0) {
      continue;
    }
    moodsByDay[note.date] = [mood];
  }

  final moodDays = <MoodDay>[
    for (final entry in moodsByDay.entries)
      MoodDay(
        date: parseDate(entry.key),
        mood: (entry.value.reduce((a, b) => a + b) / entry.value.length)
            .round(),
        done: doneByDay[entry.key] ?? 0,
        due: dueByDay[entry.key] ?? 0,
      ),
  ];
  moodDays.sort((a, b) => a.date.compareTo(b.date));
  return buildMoodInsight(moodDays);
});
