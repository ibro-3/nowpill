import 'enums.dart';

/// A pure description of when a habit is due. Decoupled from the database row
/// so the domain engines stay testable without Drift.
///
/// * `daily` — due every day.
/// * `weekdays` — due on the ISO weekdays in [weekdays] (1 = Mon … 7 = Sun).
/// * `weeklyTarget` — due any day; the goal is [targetPerWeek] completions in
///   each Monday-start week. Individual days are never "missed"; streaks are
///   counted in completed weeks.
/// * `intervalDays` — due every [intervalDays] days counting [anchorDate]
///   (the creation day) as day 0.
/// * `monthlyDays` — due on the listed days of the month ([monthDays]).
///
/// Independently, [endDate] (date-only, inclusive) caps every schedule:
/// after it the habit is never due.
class HabitSchedule {
  const HabitSchedule({
    required this.type,
    this.weekdays = const [],
    this.targetPerWeek,
    this.intervalDays = 1,
    this.monthDays = const [],
    this.endDate,
    this.anchorDate,
  });

  const HabitSchedule.daily() : this(type: HabitScheduleType.daily);

  const HabitSchedule.weekdays(List<int> weekdays)
    : this(type: HabitScheduleType.weekdays, weekdays: weekdays);

  const HabitSchedule.weeklyTarget(int targetPerWeek)
    : this(type: HabitScheduleType.weeklyTarget, targetPerWeek: targetPerWeek);

  const HabitSchedule.interval(int intervalDays, {DateTime? anchorDate})
    : this(
        type: HabitScheduleType.intervalDays,
        intervalDays: intervalDays,
        anchorDate: anchorDate,
      );

  const HabitSchedule.monthly(List<int> monthDays)
    : this(type: HabitScheduleType.monthlyDays, monthDays: monthDays);

  final HabitScheduleType type;

  /// ISO weekdays (1 = Mon … 7 = Sun) for [HabitScheduleType.weekdays].
  final List<int> weekdays;

  /// Weekly completion goal for [HabitScheduleType.weeklyTarget].
  final int? targetPerWeek;

  /// Cadence for [HabitScheduleType.intervalDays] (≥1; clamped in [isDueOn]).
  final int intervalDays;

  /// Days of the month for [HabitScheduleType.monthlyDays].
  final List<int> monthDays;

  /// Last due day (date-only, inclusive), or null for open-ended.
  final DateTime? endDate;

  /// Interval anchor (date-only): the creation day, counted as due day 0.
  /// Null anchor means every day is due (legacy/defensive).
  final DateTime? anchorDate;

  /// Whether this schedule tracks individual days (all but weeklyTarget).
  bool get isDayBased => type != HabitScheduleType.weeklyTarget;

  /// Whether the habit is due on the given calendar day.
  ///
  /// For [HabitScheduleType.weeklyTarget] every day is "due" (any day can count
  /// toward the weekly goal); day-level miss logic does not apply.
  bool isDueOn(DateTime day) {
    final end = endDate;
    if (end != null && _isAfterDay(day, end)) return false;
    switch (type) {
      case HabitScheduleType.daily:
      case HabitScheduleType.weeklyTarget:
        return true;
      case HabitScheduleType.weekdays:
        return weekdays.contains(day.weekday);
      case HabitScheduleType.intervalDays:
        final anchor = anchorDate;
        if (anchor == null) return true;
        final step = intervalDays < 1 ? 1 : intervalDays;
        return _daysBetween(_dateOnly(anchor), _dateOnly(day)) % step == 0;
      case HabitScheduleType.monthlyDays:
        return monthDays.contains(day.day);
    }
  }

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  static bool _isAfterDay(DateTime a, DateTime b) =>
      _daysBetween(_dateOnly(b), _dateOnly(a)) > 0;

  /// Whole days from [a] to [b] (b − a), date-only arithmetic.
  static int _daysBetween(DateTime a, DateTime b) => DateTime.utc(
    b.year,
    b.month,
    b.day,
  ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
}
