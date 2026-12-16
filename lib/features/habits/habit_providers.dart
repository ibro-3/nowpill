import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/time/now_provider.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/providers.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../domain/habit_score.dart';
import '../../domain/insights_engine.dart';
import '../../domain/schedule.dart';
import '../../domain/streak_engine.dart';
import '../../domain/vacation.dart' as vacation_domain;

part 'habit_providers.g.dart';

// Drift-typed providers are hand-written (riverpod_generator cannot resolve
// Drift part-file row classes). See doc/m3e_spike_decision.md.

/// Session-only routine filter on the Habits tab: null = all, otherwise a
/// routine id.
@Riverpod(keepAlive: true)
class RoutineFilterNotifier extends _$RoutineFilterNotifier {
  @override
  int? build() => null;

  void set(int? value) => state = value;
}

/// Active (non-archived) habits, reactive.
final activeHabitsProvider = StreamProvider<List<Habit>>((ref) {
  return ref.watch(habitRepositoryProvider).watchActive();
});

/// All habits including archived, reactive.
final allHabitsProvider = StreamProvider<List<Habit>>((ref) {
  return ref.watch(habitRepositoryProvider).watchAll();
});

/// Archived habits only, most recent first, reactive.
final archivedHabitsProvider = Provider<List<Habit>>((ref) {
  final archived = (ref.watch(allHabitsProvider).value ?? const <Habit>[])
      .where((habit) => habit.archivedAt != null)
      .toList();
  archived.sort((a, b) => b.archivedAt!.compareTo(a.archivedAt!));
  return archived;
});

/// A single habit, reactive.
final habitProvider = StreamProvider.family<Habit?, int>((ref, id) {
  return ref.watch(habitRepositoryProvider).watchById(id);
});

/// All check-ins for a habit, reactive.
final habitCheckinsProvider = StreamProvider.family<List<HabitCheckin>, int>((
  ref,
  habitId,
) {
  return ref.watch(habitRepositoryProvider).watchCheckins(habitId);
});

/// Explicit manual freezes for a habit, reactive (schema v2).
final habitFreezesProvider = StreamProvider.family<List<HabitFreeze>, int>((
  ref,
  habitId,
) {
  return ref.watch(habitRepositoryProvider).watchFreezes(habitId);
});

/// Explicit skip-days for a habit, reactive (schema v10).
final habitSkipsProvider = StreamProvider.family<List<HabitSkip>, int>((
  ref,
  habitId,
) {
  return ref.watch(habitRepositoryProvider).watchSkips(habitId);
});

/// All skip-days across habits, reactive.
final allSkipsProvider = StreamProvider<List<HabitSkip>>((ref) {
  return ref.watch(habitRepositoryProvider).watchAllSkips();
});

/// Days that neither count nor break: vacation-paused ∪ explicitly skipped.
/// This is the set the streak/score/insight engines treat as neutral.
final neutralDaysProvider = Provider.family<Set<String>, PausedDaysKey>((
  ref,
  key,
) {
  final paused = ref.watch(pausedDaysProvider(key));
  final skips = ref.watch(allSkipsProvider).value ?? const <HabitSkip>[];
  return {
    ...paused,
    for (final skip in skips)
      if (skip.habitUuid == key.habitUuid) skip.date,
  };
});

/// All check-ins across habits (for cross-habit stats), reactive.
final allCheckinsProvider = StreamProvider<List<HabitCheckin>>((ref) {
  return ref.watch(habitRepositoryProvider).watchAllCheckins();
});

/// All relapse events across quit habits, reactive.
final allRelapsesProvider = StreamProvider<List<HabitRelapse>>((ref) {
  return ref.watch(habitRepositoryProvider).watchAllRelapses();
});

/// All manual freezes across habits, reactive (batched sibling of
/// [habitFreezesProvider]).
final allFreezesProvider = StreamProvider<List<HabitFreeze>>((ref) {
  return ref.watch(habitRepositoryProvider).watchAllFreezes();
});

/// Habits indexed by id, reactive.
///
/// Derived per-habit providers read this map instead of watching
/// [habitProvider] once per habit: a list screen with N rows would otherwise
/// open N separate queries for the same table.
final habitsByIdProvider = Provider<Map<int, Habit>>((ref) {
  final habits = ref.watch(allHabitsProvider).value ?? const <Habit>[];
  return {for (final habit in habits) habit.id: habit};
});

/// All check-ins grouped by habit id, reactive.
final checkinsByHabitProvider = Provider<Map<int, List<HabitCheckin>>>((ref) {
  return _groupByHabit(
    ref.watch(allCheckinsProvider).value ?? const <HabitCheckin>[],
    (checkin) => checkin.habitId,
  );
});

/// All manual freezes grouped by habit id, reactive.
final freezesByHabitProvider = Provider<Map<int, List<HabitFreeze>>>((ref) {
  return _groupByHabit(
    ref.watch(allFreezesProvider).value ?? const <HabitFreeze>[],
    (freeze) => freeze.habitId,
  );
});

/// All relapses grouped by habit id, reactive.
final relapsesByHabitProvider = Provider<Map<int, List<HabitRelapse>>>((ref) {
  return _groupByHabit(
    ref.watch(allRelapsesProvider).value ?? const <HabitRelapse>[],
    (relapse) => relapse.habitId,
  );
});

/// Groups rows by habit id so every per-habit provider reads one shared list.
Map<int, List<T>> _groupByHabit<T>(Iterable<T> rows, int Function(T) habitId) {
  final grouped = <int, List<T>>{};
  for (final row in rows) {
    (grouped[habitId(row)] ??= <T>[]).add(row);
  }
  return grouped;
}

/// Planned vacation ranges, reactive (now scoped in v7).
final vacationPeriodsProvider = StreamProvider<List<VacationPeriod>>((ref) {
  return ref.watch(habitRepositoryProvider).watchVacationPeriods();
});

/// Routine targets of scoped vacations, reactive.
final vacationScopesProvider = StreamProvider<List<VacationScope>>((ref) {
  return ref.watch(habitRepositoryProvider).watchVacationScopes();
});

/// All routines, reactive (also used by the habit editor's picker).
final allRoutinesProvider = StreamProvider<List<Routine>>((ref) {
  return ref.watch(habitRepositoryProvider).watchRoutines();
});

/// Identity of one habit's pause resolution window.
typedef PausedDaysKey = ({
  DateTime start,
  String habitUuid,
  String? routineUuid,
});

/// The set of paused day keys for one habit's lifetime, reactive. Resolution
/// is per habit: scoping changes never touch the streak engine.
final pausedDaysProvider = Provider.family<Set<String>, PausedDaysKey>((
  ref,
  key,
) {
  final periods =
      ref.watch(vacationPeriodsProvider).value ?? const <VacationPeriod>[];
  final scopes =
      ref.watch(vacationScopesProvider).value ?? const <VacationScope>[];
  return vacation_domain.resolvePausedDates(
    periods: periods.map(
      (p) => vacation_domain.VacationPeriod(
        start: p.startDate,
        end: p.endDate,
        uuid: p.uuid,
        updatedAt: p.updatedAt.millisecondsSinceEpoch,
        allHabits: p.allHabits,
      ),
    ),
    scopes: scopes.map(
      (s) => vacation_domain.VacationScope(
        periodUuid: s.periodUuid,
        targetKind: s.targetKind,
        targetUuid: s.targetUuid,
        uuid: s.uuid,
        updatedAt: s.updatedAt.millisecondsSinceEpoch,
      ),
    ),
    habitUuid: key.habitUuid,
    routineUuid: key.routineUuid,
    windowStart: key.start,
    windowEnd: ref.watch(nowProvider),
  );
});

/// Habit ids paused **today**. Used by Today, Stats, and reminders.
final pausedTodayHabitIdsProvider = Provider<Set<int>>((ref) {
  final habits = ref.watch(activeHabitsProvider).value ?? const <Habit>[];
  final now = ref.watch(nowProvider);
  return {
    for (final habit in habits)
      if (ref
          .watch(
            neutralDaysProvider((
              start: habit.createdAt.toLocal(),
              habitUuid: habit.uuid,
              routineUuid: habit.routineUuid,
            )),
          )
          .contains(formatDate(now)))
        habit.id,
  };
});

/// Relapse events for a quit habit, reactive.
final habitRelapsesProvider = StreamProvider.family<List<HabitRelapse>, int>((
  ref,
  habitId,
) {
  return ref.watch(habitRepositoryProvider).watchRelapses(habitId);
});

/// The derived streak state for a habit, replayed from its check-in history.
final habitStreakProvider = Provider.family<StreakResult, int>((ref, habitId) {
  final habit = ref.watch(habitsByIdProvider)[habitId];
  if (habit == null) return StreakResult.empty;

  final checkins =
      ref.watch(checkinsByHabitProvider)[habitId] ?? const <HabitCheckin>[];
  final freezes =
      ref.watch(freezesByHabitProvider)[habitId] ?? const <HabitFreeze>[];
  final relapses =
      ref.watch(relapsesByHabitProvider)[habitId] ?? const <HabitRelapse>[];
  final start = habit.createdAt.toLocal();
  final paused = ref.watch(
    neutralDaysProvider((
      start: start,
      habitUuid: habit.uuid,
      routineUuid: habit.routineUuid,
    )),
  );
  final schedule = scheduleFromFields(
    type: habit.scheduleType,
    weekdays: habit.weekdays,
    targetPerWeek: habit.targetPerWeek,
    intervalDays: habit.intervalDays,
    monthDays: habit.monthDay == null ? null : [habit.monthDay!],
    endDate: habit.endDate == null ? null : parseDate(habit.endDate!),
    anchorDate: habit.createdAt.toLocal(),
  );

  return replayStreak(
    schedule: schedule,
    checkins: checkins.map((c) => c.date).toSet(),
    today: ref.watch(nowProvider),
    startDate: start,
    freezeMode: habit.freezeMode,
    manualFreezes: freezes.map((f) => f.date).toSet(),
    targetAmount: habit.targetAmount,
    amounts: {
      for (final c in checkins)
        if (c.amount != null) c.date: c.amount!,
    },
    kind: habit.kind,
    relapses: relapses.map((r) => r.date).toSet(),
    pausedDates: paused,
    goalMode: habit.goalMode,
  );
});

/// How the Habits tab renders: grouped cards (list) or per-habit trailing
/// year heatmaps (grid).
enum HabitsViewMode { list, grid }

/// Session-only Habits view mode (List/Grid), mirroring the routine filter.
final habitsViewModeProvider =
    NotifierProvider<HabitsViewModeNotifier, HabitsViewMode>(
      HabitsViewModeNotifier.new,
    );

class HabitsViewModeNotifier extends Notifier<HabitsViewMode> {
  @override
  HabitsViewMode build() => HabitsViewMode.list;

  void set(HabitsViewMode value) => state = value;
}

/// The derived strength score for a habit, replayed from the same history
/// as the streak — fed the streak's frozen dates so bridged days stay
/// neutral instead of decaying the score.
final habitScoreProvider = Provider.family<HabitScoreResult, int>((
  ref,
  habitId,
) {
  final habit = ref.watch(habitsByIdProvider)[habitId];
  if (habit == null) return HabitScoreResult.empty;

  final checkins =
      ref.watch(checkinsByHabitProvider)[habitId] ?? const <HabitCheckin>[];
  final relapses =
      ref.watch(relapsesByHabitProvider)[habitId] ?? const <HabitRelapse>[];
  final start = habit.createdAt.toLocal();
  final paused = ref.watch(
    neutralDaysProvider((
      start: start,
      habitUuid: habit.uuid,
      routineUuid: habit.routineUuid,
    )),
  );
  final streak = ref.watch(habitStreakProvider(habitId));

  return replayHabitScore(
    schedule: scheduleFromFields(
      type: habit.scheduleType,
      weekdays: habit.weekdays,
      targetPerWeek: habit.targetPerWeek,
      intervalDays: habit.intervalDays,
      monthDays: habit.monthDay == null ? null : [habit.monthDay!],
      endDate: habit.endDate == null ? null : parseDate(habit.endDate!),
      anchorDate: habit.createdAt.toLocal(),
    ),
    checkins: checkins.map((c) => c.date).toSet(),
    today: ref.watch(nowProvider),
    startDate: start,
    targetAmount: habit.targetAmount,
    amounts: {
      for (final c in checkins)
        if (c.amount != null) c.date: c.amount!,
    },
    pausedDates: paused,
    goalMode: habit.goalMode,
    frozenDates: streak.frozenDates,
    kind: habit.kind,
    relapses: relapses.map((r) => r.date).toSet(),
  );
});

/// Whether today's check-in satisfies the habit (measurable habits: the
/// logged amount reached the goal; a check-in without an amount counts full).
final habitCheckedTodayProvider = Provider.family<bool, int>((ref, habitId) {
  final habit = ref.watch(habitsByIdProvider)[habitId];
  final checkins =
      ref.watch(checkinsByHabitProvider)[habitId] ?? const <HabitCheckin>[];
  final today = formatDate(ref.watch(nowProvider));
  final row = checkins.where((c) => c.date == today).firstOrNull;
  if (row == null) return false;
  final target = habit?.targetAmount;
  if (target == null) return true;
  final amount = row.amount;
  if (amount == null) return true;
  return habit?.goalMode == GoalMode.atMost
      ? amount <= target
      : amount >= target;
});

/// The pure schedule for a habit (for due-day rendering).
final habitScheduleProvider = Provider.family<HabitSchedule, int>((
  ref,
  habitId,
) {
  final habit = ref.watch(habitsByIdProvider)[habitId];
  if (habit == null) return const HabitSchedule.daily();
  return scheduleFromFields(
    type: habit.scheduleType,
    weekdays: habit.weekdays,
    targetPerWeek: habit.targetPerWeek,
    intervalDays: habit.intervalDays,
    monthDays: habit.monthDay == null ? null : [habit.monthDay!],
    endDate: habit.endDate == null ? null : parseDate(habit.endDate!),
    anchorDate: habit.createdAt.toLocal(),
  );
});

/// Median completion hour (local) from timestamped check-ins; null until at
/// least five timestamps exist. Backfilled check-ins carry no timestamp and
/// never contribute.
final habitUsualHourProvider = Provider.family<int?, int>((ref, habitId) {
  final checkins =
      ref.watch(checkinsByHabitProvider)[habitId] ?? const <HabitCheckin>[];
  return usualCompletionHour([
    for (final c in checkins)
      if (c.completedAt != null) c.completedAt!,
  ]);
});

/// Mean recorded mood (1–5) over all check-ins; null when none recorded.
final habitAverageMoodProvider = Provider.family<double?, int>((ref, habitId) {
  final checkins =
      ref.watch(checkinsByHabitProvider)[habitId] ?? const <HabitCheckin>[];
  return averageMood([for (final c in checkins) c.mood]);
});

/// The other habit whose done-days most raise this habit's completion
/// probability over the last 90 mutually due days (partner lift > 5pts).
/// Null when no partner clears the evidence bar.
final habitPartnerProvider =
    Provider.family<({String name, double lift})?, int>((ref, habitId) {
      final habit = ref.watch(habitsByIdProvider)[habitId];
      if (habit == null || habit.kind == HabitKind.quit) return null;
      final habits = ref.watch(activeHabitsProvider).value ?? const <Habit>[];
      final checkinsByHabit = ref.watch(checkinsByHabitProvider);
      final ownDone = {
        for (final c in checkinsByHabit[habitId] ?? const <HabitCheckin>[])
          c.date,
      };
      final schedule = ref.watch(habitScheduleProvider(habitId));
      final today = dateOnly(ref.watch(nowProvider));
      var start = DateTime(today.year, today.month, today.day - 89);
      final created = dateOnly(habit.createdAt.toLocal());
      if (created.isAfter(start)) start = created;
      final dueDays = <String>{};
      for (var day = start; !day.isAfter(today); day = nextDay(day)) {
        if (schedule.isDueOn(day)) dueDays.add(formatDate(day));
      }
      ({String name, double lift})? best;
      for (final other in habits) {
        if (other.id == habitId || other.kind == HabitKind.quit) continue;
        final otherDone = {
          for (final c in checkinsByHabit[other.id] ?? const <HabitCheckin>[])
            c.date,
        };
        final result = completionPartnerLift(
          ownDone: ownDone,
          partnerDone: otherDone,
          dueDays: dueDays,
        );
        if (result == null || result.lift <= 0.05) continue;
        if (best == null || result.lift > best.lift) {
          best = (name: other.name, lift: result.lift);
        }
      }
      return best;
    });

/// Completion insight for one habit over a trailing window. Vacation and
/// freeze days are resolved per habit through [neutralDaysProvider].
final habitInsightProvider =
    Provider.family<HabitInsight, ({int habitId, InsightRange range})>((
      ref,
      key,
    ) {
      final habit = ref.watch(habitsByIdProvider)[key.habitId];
      if (habit == null) return HabitInsight.empty;

      final checkins =
          ref.watch(checkinsByHabitProvider)[key.habitId] ?? const [];
      final freezes =
          ref.watch(freezesByHabitProvider)[key.habitId] ?? const [];
      final relapses =
          ref.watch(relapsesByHabitProvider)[key.habitId] ?? const [];
      final paused = ref.watch(
        neutralDaysProvider((
          start: habit.createdAt.toLocal(),
          habitUuid: habit.uuid,
          routineUuid: habit.routineUuid,
        )),
      );

      return buildHabitInsight(
        schedule: ref.watch(habitScheduleProvider(key.habitId)),
        kind: habit.kind,
        startDate: habit.createdAt.toLocal(),
        today: ref.watch(nowProvider),
        checkins: checkins.map((c) => c.date).toSet(),
        pausedDates: paused,
        goalMode: habit.goalMode,
        frozenDates: freezes.map((f) => f.date).toSet(),
        relapseDates: relapses.map((r) => r.date).toSet(),
        targetAmount: habit.targetAmount,
        amounts: {
          for (final c in checkins)
            if (c.amount != null) c.date: c.amount!,
        },
        range: key.range,
      );
    });
