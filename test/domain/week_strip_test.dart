import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/habit_schedule.dart';
import 'package:nowpill/domain/heatmap.dart';
import 'package:nowpill/domain/week_strip.dart';

void main() {
  // Wednesday 2026-12-16. Week (Monday-start): 14 … 20.
  final today = DateTime(2026, 12, 16);

  List<WeekStripDay> week({
    DateTime? todayOverride,
    int firstWeekday = DateTime.monday,
    DateTime? startDate,
    HabitSchedule schedule = const HabitSchedule.daily(),
    Set<String> checkins = const {},
    Map<String, double> amounts = const {},
    Set<String> frozenDates = const {},
    double? targetAmount,
    HabitKind kind = HabitKind.build,
    Set<String> relapses = const {},
    Set<String> pausedDates = const {},
    GoalMode goalMode = GoalMode.atLeast,
    int backfillWindow = 30,
    DateTime? anchor,
  }) {
    return habitWeekDays(
      today: todayOverride ?? today,
      anchor: anchor,
      firstWeekday: firstWeekday,
      startDate: startDate ?? DateTime(2026, 1, 1),
      schedule: schedule,
      checkins: checkins,
      amounts: amounts,
      frozenDates: frozenDates,
      targetAmount: targetAmount,
      kind: kind,
      relapses: relapses,
      pausedDates: pausedDates,
      goalMode: goalMode,
      backfillWindow: backfillWindow,
    );
  }

  group('habitWeekDays', () {
    test('returns the seven days of the locale week, Monday first', () {
      final days = week();
      expect(days, hasLength(7));
      expect(days.first.date, DateTime(2026, 12, 14));
      expect(days.last.date, DateTime(2026, 12, 20));
      expect(days.first.date.weekday, DateTime.monday);
    });

    test('honours a Sunday-first locale', () {
      final days = week(firstWeekday: DateTime.sunday);
      expect(days.first.date, DateTime(2026, 12, 13));
      expect(days.first.date.weekday, DateTime.sunday);
      expect(days.last.date, DateTime(2026, 12, 19));
    });

    test('marks today and never makes future days interactive', () {
      final days = week();
      final todayCell = days.firstWhere((d) => d.isToday);
      expect(todayCell.date, today);
      expect(todayCell.interactive, isTrue);
      for (final day in days.where((d) => d.date.isAfter(today))) {
        expect(day.interactive, isFalse, reason: '${day.date}');
        expect(day.state, HeatmapDayState.inactive);
      }
    });

    test('classifies past due days: checked is done, unchecked is missed', () {
      final days = week(checkins: {'2026-12-14'});
      expect(days[0].state, HeatmapDayState.done);
      expect(days[1].state, HeatmapDayState.missed);
    });

    test('merges adjacent logged days into one run', () {
      final days = week(checkins: {'2026-12-14', '2026-12-15', '2026-12-16'});
      expect(days.take(3).map((d) => d.mergeStart), [true, false, false]);
      expect(days.take(3).map((d) => d.mergeEnd), [false, false, true]);
      expect(days[3].mergeStart, isFalse);
      expect(days[3].mergeEnd, isFalse);
    });

    test('a gap splits runs', () {
      final days = week(checkins: {'2026-12-14', '2026-12-16'});
      expect(days[0].mergeStart, isTrue);
      expect(days[0].mergeEnd, isTrue);
      expect(days[2].mergeStart, isTrue);
      expect(days[2].mergeEnd, isTrue);
    });

    test('measurable days report clamped progress', () {
      final days = week(
        checkins: {'2026-12-15'},
        amounts: {'2026-12-15': 4},
        targetAmount: 10,
      );
      expect(days[1].state, HeatmapDayState.partial);
      expect(days[1].progress, closeTo(0.4, 0.0001));
    });

    test('off-schedule days are unscheduled and never logged', () {
      final days = week(schedule: const HabitSchedule.weekdays([1]));
      expect(days[0].state, HeatmapDayState.missed); // Monday, due
      expect(days[1].state, HeatmapDayState.unscheduled); // Tuesday
      expect(days[1].mergeStart, isFalse);
    });

    test('backfill respects the habit lifetime', () {
      final youngHabit = week(startDate: DateTime(2026, 12, 15));
      expect(youngHabit[0].backfillable, isFalse); // before start
      expect(youngHabit[1].backfillable, isTrue); // yesterday
      expect(youngHabit[2].interactive, isTrue); // today
    });

    test('the backfill window boundary is inclusive', () {
      // Monday is exactly two days before today (Wednesday).
      final atBoundary = week(backfillWindow: 2);
      expect(atBoundary.first.date, DateTime(2026, 12, 14));
      expect(atBoundary.first.backfillable, isTrue);

      final pastBoundary = week(backfillWindow: 1);
      expect(pastBoundary.first.backfillable, isFalse);
    });

    test('an anchor day shifts the week while today stays the reference', () {
      final days = week(anchor: DateTime(2026, 12, 9)); // previous Wednesday
      expect(days.first.date, DateTime(2026, 12, 7));
      expect(days.any((d) => d.isToday), isFalse);
      expect(days.every((d) => !d.isFuture), isTrue);
      expect(days.every((d) => d.backfillable), isTrue);
    });

    test('vacation days are paused', () {
      final days = week(pausedDates: {'2026-12-15'});
      expect(days[1].state, HeatmapDayState.paused);
    });

    test('quit habits show clean days and relapses', () {
      final days = week(kind: HabitKind.quit, relapses: {'2026-12-15'});
      expect(days[0].state, HeatmapDayState.done);
      expect(days[1].state, HeatmapDayState.relapsed);
      // Quit days are not check-in runs: no merged pill across clean days.
      expect(days[0].mergeStart, isFalse);
    });
  });
}
