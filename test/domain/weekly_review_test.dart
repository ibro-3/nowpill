import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/stats_engine.dart';
import 'package:nowpill/domain/weekly_review.dart';

void main() {
  LeaderboardEntry entry(int id, String name, int current, int best) =>
      LeaderboardEntry(
        habitId: id,
        name: name,
        iconKey: 'spark',
        color: 1,
        currentStreak: current,
        bestStreak: best,
        isWeekly: false,
      );

  test('uses the last complete week and compares to the one before', () {
    final weeks = [
      WeekSummary(weekStart: DateTime(2026, 11, 2), habitCheckins: 3),
      WeekSummary(weekStart: DateTime(2026, 11, 9), habitCheckins: 8),
      // Current, incomplete week — never used as "last week".
      WeekSummary(weekStart: DateTime(2026, 11, 16), habitCheckins: 99),
    ];
    final review = buildWeeklyReview(
      weeks: weeks,
      leaderboard: [entry(1, 'Water', 5, 9)],
      checkedTodayHabitIds: const {1},
    );
    expect(review.lastWeekTotal, 8);
    expect(review.previousWeekTotal, 3);
    expect(review.delta, 5);
    expect(review.bestStreak, 9);
    expect(review.atRisk, isEmpty);
  });

  test('flags unchecked streaks', () {
    final review = buildWeeklyReview(
      weeks: const [],
      leaderboard: [
        entry(1, 'Water', 5, 9),
        entry(2, 'Read', 0, 2),
        entry(3, 'Move', 3, 4),
      ],
      checkedTodayHabitIds: const {1},
    );
    expect(review.atRisk, ['Move']);
    expect(review.lastWeekTotal, 0);
  });

  test('fully paused weeks are skipped in the comparison', () {
    final review = buildWeeklyReview(
      weeks: [
        WeekSummary(weekStart: DateTime(2026, 11, 2), habitCheckins: 3),
        // Fully paused last week: must not become "last week".
        WeekSummary(
          weekStart: DateTime(2026, 11, 9),
          habitCheckins: 0,
          pausedDays: 7,
        ),
        WeekSummary(weekStart: DateTime(2026, 11, 16), habitCheckins: 99),
      ],
      leaderboard: const [],
      checkedTodayHabitIds: const {},
    );
    expect(review.lastWeekTotal, 3);
    expect(review.previousWeekTotal, 0);
  });

  test('quit habits can be excluded from the at-risk list', () {
    final review = buildWeeklyReview(
      weeks: const [],
      leaderboard: [entry(1, 'Water', 5, 9), entry(2, 'Stop smoking', 30, 30)],
      checkedTodayHabitIds: const {},
      excludedHabitIds: const {2},
    );
    expect(review.atRisk, ['Water']);
  });
}
