import '../../data/db/app_database.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../domain/schedule.dart';

/// True when [habit] has a scheduled check-in on [day].
///
/// Quit habits track clean days rather than scheduled check-ins, so they never
/// count as "due" on a calendar.
bool habitIsDueOn(Habit habit, DateTime day) {
  if (habit.kind == HabitKind.quit) return false;
  return scheduleFromFields(
    type: habit.scheduleType,
    weekdays: habit.weekdays,
    targetPerWeek: habit.targetPerWeek,
    intervalDays: habit.intervalDays,
    monthDays: habit.monthDay == null ? null : [habit.monthDay!],
    endDate: habit.endDate == null ? null : parseDate(habit.endDate!),
    anchorDate: habit.createdAt.toLocal(),
  ).isDueOn(day);
}
