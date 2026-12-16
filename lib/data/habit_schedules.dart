import '../domain/date_utils.dart';
import '../domain/schedule.dart';
import 'db/app_database.dart';

/// The schedule of a persisted habit row.
///
/// Lives next to the database (not in `domain/`) because it bridges the Drift
/// row to the pure schedule type; ten call sites used to repeat the field
/// mapping by hand.
extension HabitScheduleRow on Habit {
  HabitSchedule get schedule => scheduleFromFields(
    type: scheduleType,
    weekdays: weekdays,
    targetPerWeek: targetPerWeek,
    intervalDays: intervalDays,
    monthDays: monthDay == null ? null : [monthDay!],
    endDate: endDate == null ? null : parseDate(endDate!),
    anchorDate: createdAt.toLocal(),
  );
}
