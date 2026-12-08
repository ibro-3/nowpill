import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/habit_schedule.dart';
import 'package:nowpill/domain/habit_strength_engine.dart';

/// Convenience: check-ins for every day in [start]..[end] inclusive.
Set<String> everyDay(DateTime start, DateTime end) {
  final keys = <String>{};
  for (var d = start; !d.isAfter(end); d = nextDay(d)) {
    keys.add(formatDate(d));
  }
  return keys;
}

void main() {
  group('computeHabitStrength day-based', () {
    test('30 perfect days score > 80; one miss after keeps score > 50 and '
        '< previous', () {
      final start = DateTime(2026, 11, 1);
      final perfectEnd = DateTime(2026, 11, 30);
      final perfect = computeHabitStrength(
        schedule: const HabitSchedule.daily(),
        checkins: everyDay(start, perfectEnd),
        today: perfectEnd,
        startDate: start,
      );
      expect(perfect.current, greaterThan(80));
      expect(perfect.series, hasLength(30));
      expect(perfect.series.last.score, closeTo(perfect.current, 1e-9));

      // Day 31 missed (today, unchecked): the score decays but stays high.
      final missed = computeHabitStrength(
        schedule: const HabitSchedule.daily(),
        checkins: everyDay(start, perfectEnd),
        today: DateTime(2026, 12, 1),
        startDate: start,
      );
      expect(missed.current, lessThan(perfect.current));
      expect(missed.current, greaterThan(50));
    });

    test('skipped and paused days do not change the score series', () {
      final start = DateTime(2026, 11, 1);
      final today = DateTime(2026, 11, 10);
      final checkins = everyDay(start, today)..remove('2026-11-05');

      final skipped = computeHabitStrength(
        schedule: const HabitSchedule.daily(),
        checkins: checkins,
        today: today,
        startDate: start,
        skippedDates: {'2026-11-05'},
      );
      final paused = computeHabitStrength(
        schedule: const HabitSchedule.daily(),
        checkins: checkins,
        today: today,
        startDate: start,
        pausedDates: {'2026-11-05'},
      );

      expect(skipped.series, hasLength(9));
      expect(
        skipped.series.map((e) => formatDate(e.day)),
        isNot(contains('2026-11-05')),
      );
      expect(skipped.current, closeTo(paused.current, 1e-9));
      expect(
        [for (final e in skipped.series) e.score],
        [for (final e in paused.series) e.score],
      );

      // Same history without either marker counts Nov 5 as a 0 observation.
      final missed = computeHabitStrength(
        schedule: const HabitSchedule.daily(),
        checkins: checkins,
        today: today,
        startDate: start,
      );
      expect(skipped.current, greaterThan(missed.current));
    });

    test('measurable partial progress observes the clamped amount ratio', () {
      final start = DateTime(2026, 11, 1);
      final r = computeHabitStrength(
        schedule: const HabitSchedule.daily(),
        checkins: {'2026-11-01', '2026-11-02'},
        today: DateTime(2026, 11, 2),
        startDate: start,
        targetAmount: 10,
        amounts: {'2026-11-01': 10, '2026-11-02': 5},
      );
      // Day 1: s = 0.08. Day 2: obs 0.5 -> s = 0.08 + 0.08 * 0.42 = 0.1136.
      expect(r.series.first.score, closeTo(8, 1e-6));
      expect(r.current, closeTo(11.36, 1e-6));
    });

    test('frozen day observes 0.5', () {
      final r = computeHabitStrength(
        schedule: const HabitSchedule.daily(),
        checkins: {'2026-11-01'},
        today: DateTime(2026, 11, 2),
        startDate: DateTime(2026, 11, 1),
        frozenDates: {'2026-11-02'},
      );
      expect(r.current, closeTo(11.36, 1e-6));
    });

    test('a real check-in on a skipped day still counts', () {
      final start = DateTime(2026, 11, 1);
      final r = computeHabitStrength(
        schedule: const HabitSchedule.daily(),
        checkins: everyDay(start, DateTime(2026, 11, 3)),
        today: DateTime(2026, 11, 3),
        startDate: start,
        skippedDates: {'2026-11-02'},
      );
      expect(r.series, hasLength(3));
      expect(r.current, greaterThan(20));
    });
  });

  group('computeHabitStrength interval + DST', () {
    test('every 3 days strength series covers due days across DST', () {
      // EU spring-forward 2026-03-29; calendar-day arithmetic must not shift.
      final anchor = DateTime(2026, 3, 26);
      final r = computeHabitStrength(
        schedule: const HabitSchedule.everyNDays(3),
        checkins: {'2026-03-26', '2026-03-29', '2026-04-01'},
        today: DateTime(2026, 4, 1),
        startDate: anchor,
        anchor: anchor,
      );
      expect(
        [for (final e in r.series) formatDate(e.day)],
        ['2026-03-26', '2026-03-29', '2026-04-01'],
      );
      expect(r.current, greaterThan(20));
    });
  });

  group('computeHabitStrength period-based', () {
    test('weekly: four perfect weeks score > 80 (alpha 0.35/week)', () {
      final checkins = <String>{};
      for (final ws in [
        DateTime(2026, 11, 2),
        DateTime(2026, 11, 9),
        DateTime(2026, 11, 16),
        DateTime(2026, 11, 23),
      ]) {
        checkins.add(formatDate(ws));
        checkins.add(formatDate(nextDay(ws)));
      }
      final r = computeHabitStrength(
        schedule: const HabitSchedule.weeklyTarget(2),
        checkins: checkins,
        today: DateTime(2026, 11, 29),
        startDate: DateTime(2026, 11, 2),
      );
      expect(r.series, hasLength(4));
      expect(r.series.first.day, DateTime(2026, 11, 2));
      expect(r.current, greaterThan(80));
    });

    test('monthly: two perfect months score > 80 (alpha 0.6/month)', () {
      final r = computeHabitStrength(
        schedule: const HabitSchedule.monthlyTarget(2),
        checkins: {'2026-01-05', '2026-01-06', '2026-02-10', '2026-02-11'},
        today: DateTime(2026, 2, 28),
        startDate: DateTime(2026, 1, 1),
      );
      expect(
        [for (final e in r.series) formatDate(e.day)],
        ['2026-01-01', '2026-02-01'],
      );
      // s = 1 - 0.4^2 = 0.84
      expect(r.current, closeTo(84, 1e-6));
    });

    test('weekly: a frozen week that met its target observes 1.0, not 0.5', () {
      // Week of Mon 2026-11-02, target 2, both completions logged, and the
      // week frozen under its Monday key. Goal-met wins over frozen (same
      // order as the day path): obs 1.0, alpha 0.35 -> s = 0.35 -> 35.
      final r = computeHabitStrength(
        schedule: const HabitSchedule.weeklyTarget(2),
        checkins: {'2026-11-02', '2026-11-03'},
        today: DateTime(2026, 11, 8),
        startDate: DateTime(2026, 11, 2),
        frozenDates: {'2026-11-02'},
      );
      expect(r.series, hasLength(1));
      expect(r.current, closeTo(35, 1e-6));
    });

    test('monthly: a frozen month that met its target observes 1.0, '
        'not 0.5', () {
      // Jan 2026, target 2, both completions logged, month frozen under its
      // first-day key. Goal-met wins: obs 1.0, alpha 0.6 -> s = 0.6 -> 60.
      final r = computeHabitStrength(
        schedule: const HabitSchedule.monthlyTarget(2),
        checkins: {'2026-01-05', '2026-01-06'},
        today: DateTime(2026, 1, 31),
        startDate: DateTime(2026, 1, 1),
        frozenDates: {'2026-01-01'},
      );
      expect(r.series, hasLength(1));
      expect(r.current, closeTo(60, 1e-6));
    });

    test('monthly partial month observes completions/target', () {
      final r = computeHabitStrength(
        schedule: const HabitSchedule.monthlyTarget(4),
        checkins: {'2026-01-05', '2026-01-06'},
        today: DateTime(2026, 1, 20),
        startDate: DateTime(2026, 1, 1),
      );
      // obs 0.5, alpha 0.6 -> s = 0.3
      expect(r.current, closeTo(30, 1e-6));
    });
  });

  group('computeHabitStrength quit habits', () {
    test('clean days build strength; a relapse drops it', () {
      final start = DateTime(2026, 11, 1);
      final clean = computeHabitStrength(
        schedule: const HabitSchedule.daily(),
        checkins: const {},
        today: DateTime(2026, 11, 10),
        startDate: start,
        kind: HabitKind.quit,
      );
      expect(clean.series, hasLength(10));
      expect(clean.current, greaterThan(50));

      final relapsed = computeHabitStrength(
        schedule: const HabitSchedule.daily(),
        checkins: const {},
        today: DateTime(2026, 11, 10),
        startDate: start,
        kind: HabitKind.quit,
        relapses: {'2026-11-10'},
      );
      expect(relapsed.current, lessThan(clean.current));
    });

    test('start after today yields an empty, zero result', () {
      final r = computeHabitStrength(
        schedule: const HabitSchedule.daily(),
        checkins: const {},
        today: DateTime(2026, 11, 1),
        startDate: DateTime(2026, 11, 2),
      );
      expect(r.current, 0);
      expect(r.series, isEmpty);
    });
  });
}
