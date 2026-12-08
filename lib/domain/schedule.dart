import 'enums.dart';
import 'habit_schedule.dart';

export 'habit_schedule.dart' show HabitSchedule;

/// Builds a pure [HabitSchedule] from stored habit fields. The v11 fields
/// are optional so older call sites keep compiling, but every current call
/// site passes them (an interval habit must not silently become daily).
HabitSchedule scheduleFromFields({
  required HabitScheduleType type,
  List<int>? weekdays,
  int? targetPerWeek,
  int? intervalDays,
  List<int>? monthDays,
  DateTime? endDate,
  DateTime? anchorDate,
}) {
  switch (type) {
    case HabitScheduleType.daily:
      return HabitSchedule(type: HabitScheduleType.daily, endDate: endDate);
    case HabitScheduleType.weekdays:
      return HabitSchedule(
        type: HabitScheduleType.weekdays,
        weekdays: weekdays ?? const [],
        endDate: endDate,
      );
    case HabitScheduleType.weeklyTarget:
      return HabitSchedule(
        type: HabitScheduleType.weeklyTarget,
        targetPerWeek: targetPerWeek ?? 1,
        endDate: endDate,
      );
    case HabitScheduleType.intervalDays:
      return HabitSchedule(
        type: HabitScheduleType.intervalDays,
        intervalDays: intervalDays ?? 1,
        endDate: endDate,
        anchorDate: anchorDate,
      );
    case HabitScheduleType.monthlyDays:
      return HabitSchedule(
        type: HabitScheduleType.monthlyDays,
        monthDays: monthDays ?? const [],
        endDate: endDate,
      );
  }
}

/// Whether a habit is due on [day] (delegates to its schedule).
bool habitDueOn(HabitSchedule schedule, DateTime day) => schedule.isDueOn(day);
