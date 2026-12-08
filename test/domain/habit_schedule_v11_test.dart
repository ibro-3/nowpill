import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/habit_schedule.dart';
import 'package:nowpill/domain/habit_score.dart';
import 'package:nowpill/domain/streak_engine.dart';

void main() {
  group('interval schedule', () {
    final schedule = HabitSchedule(
      type: HabitScheduleType.intervalDays,
      intervalDays: 3,
      anchorDate: DateTime(2026, 12, 1),
    );

    test('due every N days counting the anchor as day 0', () {
      expect(schedule.isDueOn(DateTime(2026, 12, 1)), isTrue);
      expect(schedule.isDueOn(DateTime(2026, 12, 2)), isFalse);
      expect(schedule.isDueOn(DateTime(2026, 12, 3)), isFalse);
      expect(schedule.isDueOn(DateTime(2026, 12, 4)), isTrue);
      expect(schedule.isDueOn(DateTime(2026, 12, 7)), isTrue);
      expect(schedule.isDueOn(DateTime(2026, 12, 8)), isFalse);
    });

    test('is day-based', () {
      expect(schedule.isDayBased, isTrue);
    });
  });

  group('monthly schedule', () {
    const schedule = HabitSchedule.monthly([1, 15]);

    test('due only on the listed days of month', () {
      expect(schedule.isDueOn(DateTime(2026, 12, 1)), isTrue);
      expect(schedule.isDueOn(DateTime(2026, 12, 15)), isTrue);
      expect(schedule.isDueOn(DateTime(2026, 12, 2)), isFalse);
      expect(schedule.isDayBased, isTrue);
    });
  });

  group('end date', () {
    final schedule = HabitSchedule(
      type: HabitScheduleType.daily,
      endDate: DateTime(2026, 12, 10),
    );

    test('inclusive on the end date, never due after', () {
      expect(schedule.isDueOn(DateTime(2026, 12, 10)), isTrue);
      expect(schedule.isDueOn(DateTime(2026, 12, 11)), isFalse);
    });
  });

  group('dayMeetsGoal modes', () {
    test('atMost passes at or under the limit, fails over', () {
      const amounts = {'2026-12-01': 1.0, '2026-12-02': 3.0};
      expect(
        dayMeetsGoal('2026-12-01', 2, amounts, goalMode: GoalMode.atMost),
        isTrue,
      );
      expect(
        dayMeetsGoal('2026-12-02', 2, amounts, goalMode: GoalMode.atMost),
        isFalse,
      );
      // No amount logged counts as under the limit.
      expect(
        dayMeetsGoal('2026-12-03', 2, amounts, goalMode: GoalMode.atMost),
        isTrue,
      );
    });

    test('atLeast is unchanged', () {
      const amounts = {'2026-12-01': 1.0, '2026-12-02': 3.0};
      expect(
        dayMeetsGoal('2026-12-01', 2, amounts, goalMode: GoalMode.atLeast),
        isFalse,
      );
      expect(
        dayMeetsGoal('2026-12-02', 2, amounts, goalMode: GoalMode.atLeast),
        isTrue,
      );
    });
  });

  group('atMost streak and score', () {
    // Dec 2..9 elapsed, Dec 10 is today.
    final today = DateTime(2026, 12, 10);
    final start = DateTime(2026, 12, 2);
    const schedule = HabitSchedule.daily();

    Map<String, double> amounts({required double dec8}) => {
      for (var d = 2; d <= 9; d++)
        if (d != 9) formatDate(DateTime(2026, 12, d)): d == 8 ? dec8 : 1.0,
    };

    StreakResult streak(Map<String, double> amounts) => replayStreak(
      schedule: schedule,
      checkins: amounts.keys.toSet(),
      today: today,
      startDate: start,
      freezeMode: FreezeMode.manual,
      targetAmount: 2,
      amounts: amounts,
      goalMode: GoalMode.atMost,
    );

    test('elapsed unlogged days are implicit cleans; over-limit breaks', () {
      // Dec 2..7 under, Dec 8 over (miss), Dec 9 unlogged (implicit clean).
      final broken = streak(amounts(dec8: 5));
      expect(broken.currentStreak, 1);
      expect(broken.bestStreak, 6);

      // Dec 8 under too: Dec 2..9 all met (Dec 9 implicit), today pending.
      final clean = streak(amounts(dec8: 1));
      expect(clean.currentStreak, 8);
    });

    test('score gains on implicit cleans and decays over the limit', () {
      HabitScoreResult score(Map<String, double> amounts) => replayHabitScore(
        schedule: schedule,
        checkins: amounts.keys.toSet(),
        today: today,
        startDate: start,
        targetAmount: 2,
        amounts: amounts,
        goalMode: GoalMode.atMost,
      );

      final clean = score(amounts(dec8: 1));
      final broken = score(amounts(dec8: 5));
      expect(clean.completedDays, 8);
      expect(broken.score, lessThan(clean.score));
    });
  });
}
