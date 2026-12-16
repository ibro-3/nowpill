import '../../data/db/app_database.dart';
import '../../data/habit_schedules.dart';
import '../../domain/enums.dart';

/// True when [habit] has a scheduled check-in on [day].
///
/// Quit habits track clean days rather than scheduled check-ins, so they never
/// count as "due" on a calendar.
bool habitIsDueOn(Habit habit, DateTime day) {
  if (habit.kind == HabitKind.quit) return false;
  return habit.schedule.isDueOn(day);
}
