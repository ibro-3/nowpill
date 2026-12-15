import '../../data/db/app_database.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../domain/habit_ordering.dart';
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

  /// The habit's reminder as minutes since local midnight, or null.
  ///
  /// Reminder times are stored in UTC but mean a wall-clock time on the
  /// device, so the conversion to the local zone happens here once for the
  /// timeline instead of in each widget.
  int? get reminderMinutes {
    final reminder = habit.reminderTime;
    if (reminder == null) return null;
    final local = reminder.toLocal();
    return local.hour * 60 + local.minute;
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
  const TodayViewModel({required this.habits});

  static const TodayViewModel empty = TodayViewModel(habits: []);

  /// Active habits due on the selected day (weekly-target habits are always
  /// due), each with its today check-in state.
  final List<TodayHabit> habits;

  /// Total items that count toward today's progress.
  int get total => habits.length;

  /// Items already done today.
  int get done => habits.where((h) => h.checkedToday).length;

  /// Open items remaining (unchecked habits).
  int get remaining => total - done;

  /// The next habit still to do today — the first unchecked item in the
  /// dashboard's unchecked-first ordering. Null when everything is done
  /// (or nothing is scheduled).
  TodayHabit? get upNext {
    for (final habit in habits) {
      if (!habit.checkedToday) return habit;
    }
    return null;
  }

  /// Reminder minutes (local time of day) per habit id, for the day timeline.
  ///
  /// A null value is a habit without a reminder; the timeline groups those
  /// under Anytime. This mirrors [TodayHabit.reminderMinutes] so the timeline
  /// and the Up Next card read the same stored reminder.
  Map<int, int?> get reminderMinutes => {
    for (final item in habits) item.habit.id: item.reminderMinutes,
  };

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
  HabitSort habitSort = HabitSort.manual,
  Map<int, int> streakById = const {},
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
    final schedule = scheduleFromFields(
      type: habit.scheduleType,
      weekdays: habit.weekdays,
      targetPerWeek: habit.targetPerWeek,
      intervalDays: habit.intervalDays,
      monthDays: habit.monthDay == null ? null : [habit.monthDay!],
      endDate: habit.endDate == null ? null : parseDate(habit.endDate!),
      anchorDate: habit.createdAt.toLocal(),
    );
    if (!schedule.isDueOn(now)) continue;
    final row = todayCheckins[habit.id];
    final amount = row?.amount;
    // Measurable habits count as done only at 100% of the goal (atMost: at
    // or under the limit); a check-in without an amount (one-tap / legacy)
    // counts as full.
    final target = habit.targetAmount;
    final checked =
        row != null &&
        (target == null ||
            amount == null ||
            (habit.goalMode == GoalMode.atMost
                ? amount <= target
                : amount >= target));
    dueHabits.add(
      TodayHabit(habit: habit, checkedToday: checked, amountToday: amount),
    );
  }
  // Unchecked habits first so the actionable ones lead the section; the
  // user's sort choice only orders items within each group.
  dueHabits.sort((a, b) {
    if (a.checkedToday != b.checkedToday) return a.checkedToday ? 1 : -1;
    return compareHabitOrder(
      sort: habitSort,
      aSortOrder: a.habit.sortOrder,
      bSortOrder: b.habit.sortOrder,
      aName: a.habit.name,
      bName: b.habit.name,
      aReminderMinutes: a.reminderMinutes,
      bReminderMinutes: b.reminderMinutes,
      aStreak: streakById[a.habit.id] ?? 0,
      bStreak: streakById[b.habit.id] ?? 0,
    );
  });

  return TodayViewModel(habits: dueHabits);
}
