import 'enums.dart';
import 'habit_schedule.dart';

export 'habit_schedule.dart' show HabitSchedule;

/// Builds a pure [HabitSchedule] from stored habit fields.
HabitSchedule scheduleFromFields({
  required HabitScheduleType type,
  List<int>? weekdays,
  int? targetPerWeek,
  int? intervalDays,
  int? targetPerMonth,
}) {
  switch (type) {
    case HabitScheduleType.daily:
      return const HabitSchedule.daily();
    case HabitScheduleType.weekdays:
      return HabitSchedule.weekdays(weekdays ?? const []);
    case HabitScheduleType.weeklyTarget:
      return HabitSchedule.weeklyTarget(targetPerWeek ?? 1);
    case HabitScheduleType.everyNDays:
      return HabitSchedule.everyNDays(intervalDays ?? 1);
    case HabitScheduleType.monthlyTarget:
      return HabitSchedule.monthlyTarget(targetPerMonth ?? 1);
  }
}

/// Whether a habit is due on [day] (delegates to its schedule). [anchor] is
/// the habit's start date for every-N-days schedules; see
/// [HabitSchedule.isDueOn].
bool habitDueOn(HabitSchedule schedule, DateTime day, {DateTime? anchor}) =>
    schedule.isDueOn(day, anchor: anchor);
