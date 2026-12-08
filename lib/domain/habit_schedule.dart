import 'date_utils.dart';
import 'enums.dart';

/// A pure description of when a habit is due. Decoupled from the database row
/// so the domain engines stay testable without Drift.
///
/// * `daily` — due every day.
/// * `weekdays` — due on the ISO weekdays in [weekdays] (1 = Mon … 7 = Sun).
/// * `weeklyTarget` — due any day; the goal is [targetPerWeek] completions in
///   each Monday-start week. Individual days are never "missed"; streaks are
///   counted in completed weeks.
/// * `everyNDays` — due every [intervalDays] days counted from an anchor
///   date (in this app, the habit's start date). Off-days are unscheduled.
/// * `monthlyTarget` — due any day; the goal is [targetPerMonth] completions
///   in each calendar month. Individual days are never "missed"; streaks are
///   counted in completed months.
class HabitSchedule {
  const HabitSchedule({
    required this.type,
    this.weekdays = const [],
    this.targetPerWeek,
    this.intervalDays,
    this.targetPerMonth,
  });

  const HabitSchedule.daily() : this(type: HabitScheduleType.daily);

  const HabitSchedule.weekdays(List<int> weekdays)
    : this(type: HabitScheduleType.weekdays, weekdays: weekdays);

  const HabitSchedule.weeklyTarget(int targetPerWeek)
    : this(type: HabitScheduleType.weeklyTarget, targetPerWeek: targetPerWeek);

  const HabitSchedule.everyNDays(int intervalDays)
    : this(type: HabitScheduleType.everyNDays, intervalDays: intervalDays);

  const HabitSchedule.monthlyTarget(int targetPerMonth)
    : this(
        type: HabitScheduleType.monthlyTarget,
        targetPerMonth: targetPerMonth,
      );

  final HabitScheduleType type;

  /// ISO weekdays (1 = Mon … 7 = Sun) for [HabitScheduleType.weekdays].
  final List<int> weekdays;

  /// Weekly completion goal for [HabitScheduleType.weeklyTarget].
  final int? targetPerWeek;

  /// Days between due dates for [HabitScheduleType.everyNDays].
  final int? intervalDays;

  /// Monthly completion goal for [HabitScheduleType.monthlyTarget].
  final int? targetPerMonth;

  /// Whether this schedule tracks individual days (daily / weekdays /
  /// everyNDays) as opposed to whole periods (weeklyTarget / monthlyTarget).
  bool get isDayBased =>
      type != HabitScheduleType.weeklyTarget &&
      type != HabitScheduleType.monthlyTarget;

  /// Whether the habit is due on the given calendar day.
  ///
  /// For [HabitScheduleType.weeklyTarget] and
  /// [HabitScheduleType.monthlyTarget] every day is "due" (any day can count
  /// toward the period goal); day-level miss logic does not apply.
  ///
  /// For [HabitScheduleType.everyNDays] the due days are the anchor day and
  /// every [intervalDays]-th calendar day after it, so [anchor] is required:
  /// with `anchor == null` the habit is never due (it must never silently
  /// fall back to daily). Callers with a habit start date pass it as the
  /// anchor. Day counting uses UTC date-only arithmetic ([daysBetween]) so
  /// DST transitions cannot shift due days.
  bool isDueOn(DateTime day, {DateTime? anchor}) {
    switch (type) {
      case HabitScheduleType.daily:
      case HabitScheduleType.weeklyTarget:
      case HabitScheduleType.monthlyTarget:
        return true;
      case HabitScheduleType.weekdays:
        return weekdays.contains(day.weekday);
      case HabitScheduleType.everyNDays:
        final n = intervalDays;
        if (anchor == null || n == null || n <= 0) return false;
        final delta = daysBetween(anchor, day);
        return delta >= 0 && delta % n == 0;
    }
  }
}
