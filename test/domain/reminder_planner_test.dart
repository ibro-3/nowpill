import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/habit_schedule.dart';
import 'package:nowpill/domain/reminder_planner.dart';

void main() {
  // 2026-11-23 is a Monday.
  final now = DateTime(2026, 11, 23, 8);
  final at9 = DateTime(2026, 11, 23, 9);

  group('planHabitReminders', () {
    test('null reminder time yields nothing', () {
      final r = planHabitReminders(
        habitName: 'Meditate',
        schedule: const HabitSchedule.daily(),
        reminderTime: null,
        now: now,
        checkedDays: const {},
      );
      expect(r, isEmpty);
    });

    test('daily plans the next 7 days at the reminder time', () {
      final r = planHabitReminders(
        habitName: 'Meditate',
        schedule: const HabitSchedule.daily(),
        reminderTime: at9,
        now: now,
        checkedDays: const {},
      );
      expect(r, hasLength(7));
      expect(r.first.when, DateTime(2026, 11, 23, 9));
      expect(r.last.when, DateTime(2026, 11, 29, 9));
      expect(r.every((o) => o.label == 'Meditate'), isTrue);
    });

    test('skips today when the reminder time already passed', () {
      final r = planHabitReminders(
        habitName: 'Meditate',
        schedule: const HabitSchedule.daily(),
        reminderTime: DateTime(2026, 11, 23, 7),
        now: now, // 08:00, reminder was 07:00
        checkedDays: const {},
        count: 3,
      );
      expect(r.first.when, DateTime(2026, 11, 24, 7));
      expect(r, hasLength(3));
    });

    test('skips days already checked in', () {
      final r = planHabitReminders(
        habitName: 'Meditate',
        schedule: const HabitSchedule.daily(),
        reminderTime: at9,
        now: now,
        checkedDays: const {'2026-11-23', '2026-11-25'},
        count: 3,
      );
      expect(r.map((o) => o.when.day).toList(), [24, 26, 27]);
    });

    test('skips planned vacation days', () {
      final r = planHabitReminders(
        habitName: 'Meditate',
        schedule: const HabitSchedule.daily(),
        reminderTime: at9,
        now: now,
        checkedDays: const {},
        pausedDays: const {'2026-11-24', '2026-11-26'},
        count: 3,
      );
      expect(r.map((o) => o.when.day).toList(), [23, 25, 27]);
    });

    test('weekdays schedule only fires on listed days', () {
      // Mon/Wed/Fri = 1/3/5.
      final r = planHabitReminders(
        habitName: 'Gym',
        schedule: const HabitSchedule.weekdays([1, 3, 5]),
        reminderTime: at9,
        now: now,
        checkedDays: const {},
        count: 4,
      );
      // Mon 23, Wed 25, Fri 27, Mon 30.
      expect(r.map((o) => o.when.day).toList(), [23, 25, 27, 30]);
      expect(r.every((o) => [1, 3, 5].contains(o.when.weekday)), isTrue);
    });

    test('weeklyTarget fires every day', () {
      final r = planHabitReminders(
        habitName: 'Journal',
        schedule: const HabitSchedule.weeklyTarget(3),
        reminderTime: at9,
        now: now,
        checkedDays: const {},
        count: 2,
      );
      expect(r.map((o) => o.when.day).toList(), [23, 24]);
    });

    test('planHabitReminders with anchor: every-3-days habit plans only '
        'anchored days', () {
      final r = planHabitReminders(
        habitName: 'Water',
        schedule: const HabitSchedule.everyNDays(3),
        reminderTime: at9,
        now: now, // Mon 2026-11-23 08:00, also the anchor day.
        checkedDays: const {},
        count: 3,
        anchor: DateTime(2026, 11, 23),
      );
      expect(r.map((o) => o.when.day).toList(), [23, 26, 29]);
    });

    test('every-3-days habit without an anchor is never due', () {
      final r = planHabitReminders(
        habitName: 'Water',
        schedule: const HabitSchedule.everyNDays(3),
        reminderTime: at9,
        now: now,
        checkedDays: const {},
        count: 3,
      );
      expect(r, isEmpty);
    });

    test('count zero yields nothing', () {
      final r = planHabitReminders(
        habitName: 'Meditate',
        schedule: const HabitSchedule.daily(),
        reminderTime: at9,
        now: now,
        checkedDays: const {},
        count: 0,
      );
      expect(r, isEmpty);
    });
  });

  group('planStackedReminder', () {
    final triggerAt = DateTime(2026, 11, 23, 8, 30);

    test('stacked reminder fires delayMinutes after trigger, unless target '
        'done/paused', () {
      final occ = planStackedReminder(
        targetName: 'Water',
        targetHabitId: 5,
        dayKey: '2026-11-23',
        triggerCompletedAt: triggerAt,
        delayMinutes: 15,
        targetCheckedDays: const {},
        targetPausedDays: const {},
      );
      expect(occ, isNotNull);
      expect(occ!.when, DateTime(2026, 11, 23, 8, 45));
      expect(occ.label, 'Water');
      expect(occ.itemId, 5);
      expect(occ.dayKey, '2026-11-23');
      // Reuses the plain habit payload so Done applies to the target habit.
      expect(occ.payload, 'habit:5:2026-11-23:Water');

      final done = planStackedReminder(
        targetName: 'Water',
        targetHabitId: 5,
        dayKey: '2026-11-23',
        triggerCompletedAt: triggerAt,
        delayMinutes: 15,
        targetCheckedDays: const {'2026-11-23'},
        targetPausedDays: const {},
      );
      expect(done, isNull);

      final paused = planStackedReminder(
        targetName: 'Water',
        targetHabitId: 5,
        dayKey: '2026-11-23',
        triggerCompletedAt: triggerAt,
        delayMinutes: 15,
        targetCheckedDays: const {},
        targetPausedDays: const {'2026-11-23'},
      );
      expect(paused, isNull);
    });

    test('zero delay fires at the trigger moment', () {
      final occ = planStackedReminder(
        targetName: 'Water',
        targetHabitId: 5,
        dayKey: '2026-11-23',
        triggerCompletedAt: triggerAt,
        delayMinutes: 0,
        targetCheckedDays: const {},
        targetPausedDays: const {},
      );
      expect(occ!.when, triggerAt);
    });
  });

  group('briefing reminders', () {
    test('ids are distinct from habit slots and from each other', () {
      expect(
        briefingReminderId(0, evening: false),
        isNot(briefingReminderId(0, evening: true)),
      );
      expect(
        briefingReminderId(0, evening: false),
        isNot(briefingReminderId(1, evening: false)),
      );
      for (var day = 0; day < 7; day++) {
        expect(briefingReminderId(day, evening: false), greaterThan(200000));
        expect(briefingReminderId(day, evening: true), greaterThan(200000));
      }
    });
  });

  group('notification ids', () {
    test('habit slots are stable and distinct', () {
      expect(habitReminderId(1, 0), 100100);
      expect(habitReminderId(1, 1), 100101);
      expect(habitReminderId(2, 0), 100200);
      expect(habitReminderId(1, 0), isNot(habitReminderId(2, 0)));
    });

    test('stacked slot is stable and outside the regular slots', () {
      expect(stackedReminderId(5), 100590);
      expect(stackedReminderId(5), isNot(habitReminderId(5, 0)));
      expect(stackedReminderId(5), isNot(stackedReminderId(6)));
    });
  });
}
