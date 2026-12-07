import 'date_utils.dart';
import 'habit_schedule.dart';

/// A single planned reminder occurrence, produced purely from a habit's
/// schedule and reminder time. The notification layer turns these into
/// platform schedules; keeping the computation pure makes it testable without
/// any plugin or clock.
class ReminderOccurrence {
  const ReminderOccurrence({
    required this.when,
    required this.label,
    this.itemId = 0,
    this.dayKey,
  });

  /// The local date-time the reminder should fire.
  final DateTime when;

  /// Human-readable subject (habit name) for the notification.
  final String label;

  /// The habit id the Done action applies to.
  final int itemId;

  /// For habits: the local day (`yyyy-MM-dd`) the reminder is for, so a Done
  /// action checks in that exact day even if tapped after midnight.
  final String? dayKey;

  /// Notification payload: `habit:<id>:<dayKey>:<label>`.
  /// The label lets the background snooze re-show the notification text.
  String get payload => 'habit:$itemId:${dayKey ?? ''}:$label';
}

/// Plans the next [count] reminder occurrences for a habit, starting from
/// [now], honoring its schedule and skipping days already checked in.
///
/// [reminderTime] supplies the time-of-day (only hour/minute are used).
/// [checkedDays] is the set of `yyyy-MM-dd` days already completed — a
/// reminder is never planned for a day the habit is already done.
/// [pausedDays] (also `yyyy-MM-dd`) are planned-vacation days: neutral and
/// silent. A real check-in on a paused day still removes its reminder via
/// [checkedDays].
///
/// * daily / weeklyTarget / monthlyTarget — every day is eligible.
/// * weekdays — only the listed ISO weekdays.
/// * everyNDays — only due days counted from [anchor] (the habit's start
///   date; without an anchor the habit is never due, never silently daily).
///
/// Returns at most [count] occurrences, soonest first. If [reminderTime] is
/// null the result is empty (no reminder configured).
List<ReminderOccurrence> planHabitReminders({
  required String habitName,
  required HabitSchedule schedule,
  required DateTime? reminderTime,
  required DateTime now,
  required Set<String> checkedDays,
  Set<String> pausedDays = const {},
  int count = 7,
  int habitId = 0,
  DateTime? anchor,
}) {
  if (reminderTime == null || count <= 0) return const [];
  final local = reminderTime.toLocal();
  final result = <ReminderOccurrence>[];
  var day = DateTime(now.year, now.month, now.day);

  // Scan forward enough days to find `count` eligible occurrences. Weekday
  // schedules may skip many days, so bound the scan generously.
  for (var i = 0; i < 366 && result.length < count; i++) {
    final key = formatDate(day);
    final eligible =
        schedule.isDueOn(day, anchor: anchor) &&
        !checkedDays.contains(key) &&
        !pausedDays.contains(key);
    if (eligible) {
      final when = DateTime(
        day.year,
        day.month,
        day.day,
        local.hour,
        local.minute,
      );
      // Only future occurrences (a reminder earlier today has already passed).
      if (when.isAfter(now)) {
        result.add(
          ReminderOccurrence(
            when: when,
            label: habitName,
            itemId: habitId,
            dayKey: key,
          ),
        );
      }
    }
    day = nextDay(day);
  }
  return result;
}

/// Stable notification id for a habit's reminder slot. Slots are numbered so
/// the next N occurrences can be cancelled/replaced independently.
int habitReminderId(int habitId, int slot) => 100000 + habitId * 100 + slot;
