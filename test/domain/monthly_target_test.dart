import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/schedule.dart';
import 'package:nowpill/domain/streak_engine.dart';

void main() {
  /// All day keys in [month] of [year] (`yyyy-MM-dd`).
  Set<String> allDaysOf(int year, int month) {
    final days = daysInMonth(year, month);
    return {
      for (var d = 1; d <= days; d++) formatDate(DateTime(year, month, d)),
    };
  }

  StreakResult replay(
    Set<String> checkins, {
    required DateTime start,
    required DateTime today,
    int target = 2,
    Set<String> pausedDates = const {},
    Set<String> skippedDates = const {},
  }) {
    return replayStreak(
      schedule: HabitSchedule.monthlyTarget(target),
      checkins: checkins,
      today: today,
      startDate: start,
      pausedDates: pausedDates,
      skippedDates: skippedDates,
    );
  }

  group('monthlyTarget schedule', () {
    test('monthlyTarget is due any day but not day-based', () {
      const s = HabitSchedule.monthlyTarget(10);
      expect(s.isDueOn(DateTime(2026, 11, 21)), isTrue);
      expect(s.isDueOn(DateTime(2026, 11, 22)), isTrue);
      expect(s.isDayBased, isFalse);
      expect(s.targetPerMonth, 10);
    });

    test('scheduleFromFields carries targetPerMonth', () {
      final s = scheduleFromFields(
        type: HabitScheduleType.monthlyTarget,
        targetPerMonth: 12,
      );
      expect(s.targetPerMonth, 12);
    });
  });

  group('monthly-target streak replay', () {
    test('monthly target 10: streak counts completed months', () {
      final january = {
        for (var d = 1; d <= 10; d++) formatDate(DateTime(2026, 1, d)),
      };
      final r = replay(
        january,
        start: DateTime(2026, 1, 1),
        today: DateTime(2026, 1, 20),
        target: 10,
      );
      expect(r.currentStreak, 1);
      expect(r.completedDays, 10);
    });

    test('monthly target 10: an elapsed short month resets the streak', () {
      final january = {
        for (var d = 1; d <= 10; d++) formatDate(DateTime(2026, 1, d)),
      };
      final februaryShort = {for (var d = 1; d <= 9; d++) '2026-02-0$d'};
      final march = {
        for (var d = 1; d <= 10; d++) formatDate(DateTime(2026, 3, d)),
      };
      final r = replay(
        {...january, ...februaryShort, ...march},
        start: DateTime(2026, 1, 1),
        today: DateTime(2026, 3, 15),
        target: 10,
      );
      // January complete, February 9/10 (missed), March complete.
      expect(r.currentStreak, 1);
      expect(r.bestStreak, 1);
    });

    test('consecutive completed months accumulate; token per 2 months', () {
      final r = replay(
        {'2026-01-05', '2026-01-06', '2026-02-10', '2026-02-11'},
        start: DateTime(2026, 1, 5),
        today: DateTime(2026, 2, 20),
      );
      expect(r.currentStreak, 2);
      expect(r.bestStreak, 2);
      expect(r.completedDays, 4);
      expect(monthsPerToken, 2);
      expect(r.tokens, 1);
      expect(r.earnEvents, {'2026-02-01'}); // frozen key = first of month
    });

    test('current month below target is not penalized', () {
      final r = replay(
        {'2026-01-05', '2026-01-06', '2026-02-10'},
        start: DateTime(2026, 1, 1),
        today: DateTime(2026, 2, 15),
      );
      expect(r.currentStreak, 1);
      expect(r.frozenDates, isEmpty);
    });

    test('all-paused month is neutral', () {
      final r = replay(
        {'2026-01-05', '2026-01-06', '2026-03-03', '2026-03-04'},
        start: DateTime(2026, 1, 1),
        today: DateTime(2026, 3, 10),
        pausedDates: allDaysOf(2026, 2),
      );
      expect(r.currentStreak, 2);
      expect(r.bestStreak, 2);
      expect(r.frozenDates, isEmpty);
    });

    test('all-skipped month is neutral like a paused month', () {
      final r = replay(
        {'2026-01-05', '2026-01-06', '2026-03-03', '2026-03-04'},
        start: DateTime(2026, 1, 1),
        today: DateTime(2026, 3, 10),
        skippedDates: allDaysOf(2026, 2),
      );
      expect(r.currentStreak, 2);
      expect(r.frozenDates, isEmpty);
    });

    test('freeze bridges a missed month; frozen key is the 1st', () {
      final r = replay(
        {
          '2026-01-05', '2026-01-06',
          '2026-02-10', '2026-02-11',
          // March missed -> frozen (token earned by two completed months)
          '2026-04-02', '2026-04-03',
        },
        start: DateTime(2026, 1, 1),
        today: DateTime(2026, 4, 10),
      );
      expect(r.frozenDates, {'2026-03-01'});
      // Token earned at month 2, spent on March, re-earned at month 4.
      expect(r.tokens, 1);
      expect(r.earnEvents, {'2026-02-01', '2026-04-01'});
      expect(r.currentStreak, 4);
    });

    test('partial measurable days do not count toward the monthly target', () {
      final r = replayStreak(
        schedule: const HabitSchedule.monthlyTarget(2),
        checkins: {'2026-01-05', '2026-01-06', '2026-01-07'},
        today: DateTime(2026, 1, 31),
        startDate: DateTime(2026, 1, 1),
        targetAmount: 10,
        amounts: {'2026-01-05': 5, '2026-01-06': 10, '2026-01-07': 10},
      );
      expect(r.currentStreak, 1);
      expect(r.completedDays, 2);
    });
  });
}
