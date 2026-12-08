import '../../data/db/app_database.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../domain/schedule.dart';

/// A habit shown in the Today dashboard, paired with whether it is already
/// checked in today.
class TodayHabit {
  const TodayHabit({
    required this.habit,
    required this.checkedToday,
    this.amountToday,
  });

  final Habit habit;

  /// Whether today's check-in satisfies the habit (measurable habits: the
  /// logged amount reached the numeric goal; classic habits: any check-in).
  final bool checkedToday;

  /// Today's logged amount for measurable habits (null when none yet).
  final double? amountToday;

  /// The numeric daily goal, when this is a measurable habit.
  double? get targetAmount => habit.targetAmount;

  /// 0…1 progress toward today's numeric goal (measurable habits only).
  double get amountProgress {
    final target = targetAmount;
    if (target == null || target <= 0) return checkedToday ? 1 : 0;
    return ((amountToday ?? 0) / target).clamp(0.0, 1.0);
  }
}

/// Everything the Today dashboard renders, derived reactively from habit
/// check-ins.
///
/// Sections follow the plan's order: habits due, then (in the UI) quit habits
/// and done-today habits. Completed items stay visible (collapsed at the
/// bottom) so the day's progress — and the all-done celebration — remain
/// meaningful after the last check-off.
class TodayViewModel {
  const TodayViewModel({required this.habits, this.byRoutine = const {}});

  static const TodayViewModel empty = TodayViewModel(habits: []);

  /// Active habits due on the selected day (weekly-target habits are always
  /// due), each with its today check-in state.
  final List<TodayHabit> habits;

  /// The same due habits grouped by routine id for the Today sections.
  /// Unrouted habits sit under key 0 (labelled "Any time" in the UI).
  /// Within each section the flat-list sort (unchecked first, then
  /// `sortOrder`) is preserved. Empty for hand-built view models that only
  /// fill [habits] (e.g. widget snapshots built elsewhere).
  final Map<int, List<TodayHabit>> byRoutine;

  /// Total items that count toward today's progress.
  int get total => habits.length;

  /// Items already done today.
  int get done => habits.where((h) => h.checkedToday).length;

  /// Open items remaining (unchecked habits).
  int get remaining => total - done;

  /// 0…1 completion fraction (0 when there is nothing scheduled).
  double get progress => total == 0 ? 0 : done / total;

  /// Whether there is work scheduled and every item is done.
  bool get allDone => total > 0 && remaining == 0;
}

/// Computes the Today view model from raw rows. Shared by the dashboard
/// provider and the home-screen widget snapshot so both stay in lockstep.
TodayViewModel computeTodayViewModel({
  required List<Habit> habits,
  required List<HabitCheckin> checkins,
  required DateTime now,
  Set<int> pausedHabitIds = const {},
  Set<int> skippedHabitIds = const {},
}) {
  final todayKey = formatDate(now);

  // Today's check-in rows per habit (a row's presence = checked; amount is
  // null for classic one-tap check-ins).
  final todayCheckins = <int, HabitCheckin>{};
  for (final c in checkins) {
    if (c.date == todayKey) todayCheckins[c.habitId] = c;
  }

  final dueHabits = <TodayHabit>[];
  for (final habit in habits) {
    // Quit habits are tracked through their clean-day streak, not a daily
    // check-in; they get their own section on Today.
    if (habit.kind == HabitKind.quit) continue;
    if (pausedHabitIds.contains(habit.id)) continue;
    // Explicitly skipped for the selected day: hidden from the due list
    // (neutral — the streak impact flows through skippedDates instead).
    if (skippedHabitIds.contains(habit.id)) continue;
    final schedule = scheduleFromFields(
      type: habit.scheduleType,
      weekdays: habit.weekdays,
      targetPerWeek: habit.targetPerWeek,
      intervalDays: habit.intervalDays,
      targetPerMonth: habit.targetPerMonth,
    );
    if (!schedule.isDueOn(now, anchor: habit.createdAt.toLocal())) continue;
    final row = todayCheckins[habit.id];
    final amount = row?.amount;
    // Measurable habits count as done only at 100% of the goal; a check-in
    // without an amount (one-tap / legacy) counts as full.
    final target = habit.targetAmount;
    final checked =
        row != null && (target == null || amount == null || amount >= target);
    dueHabits.add(
      TodayHabit(habit: habit, checkedToday: checked, amountToday: amount),
    );
  }
  // Unchecked habits first so the actionable ones lead the section.
  dueHabits.sort((a, b) {
    if (a.checkedToday != b.checkedToday) return a.checkedToday ? 1 : -1;
    return a.habit.sortOrder.compareTo(b.habit.sortOrder);
  });

  // Group by routine (key 0 = unrouted). Iterating the sorted flat list
  // preserves the within-section order for free.
  final byRoutine = <int, List<TodayHabit>>{};
  for (final item in dueHabits) {
    byRoutine.putIfAbsent(item.habit.routineId ?? 0, () => []).add(item);
  }

  return TodayViewModel(habits: dueHabits, byRoutine: byRoutine);
}
