import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/insights_engine.dart';

void main() {
  group('computeStreakRisks', () {
    final now = DateTime(2026, 12, 10, 15); // 3pm

    StreakRiskCandidate c(
      int id,
      String name, {
      int streak = 5,
      int? usualHour,
    }) => StreakRiskCandidate(
      habitId: id,
      name: name,
      currentStreak: streak,
      usualHour: usualHour,
    );

    test('includes habits ≥2h past usual time, sorted by overdue desc', () {
      final risks = computeStreakRisks(
        now: now,
        candidates: [
          c(1, 'Read', usualHour: 14), // 1h over: grace, excluded
          c(2, 'Run', usualHour: 7), // 8h over
          c(3, 'Meditate', usualHour: 12), // 3h over
        ],
      );

      expect(risks.map((r) => r.habitId), [2, 3]);
      expect(risks.first.hoursOverdue, 8);
      expect(risks.first.name, 'Run');
    });

    test('excludes zero streaks and unknown usual hours', () {
      final risks = computeStreakRisks(
        now: now,
        candidates: [
          c(1, 'New', streak: 0, usualHour: 6),
          c(2, 'NoTime', usualHour: null),
        ],
      );

      expect(risks, isEmpty);
    });
  });

  group('completionPartnerLift', () {
    final due = {
      for (var d = 1; d <= 20; d++) formatDate(DateTime(2026, 12, d)),
    };

    test('lift is P(own|partner) − P(own)', () {
      final partnerDone = due.take(10).toSet();
      final ownDone = {...partnerDone.take(9), ...due.skip(18)};
      final lift = completionPartnerLift(
        ownDone: ownDone,
        partnerDone: partnerDone,
        dueDays: due,
      );

      expect(lift, isNotNull);
      // P(own|partner)=0.9, P(own)=11/20=0.55 → lift 0.35.
      expect(lift!.lift, closeTo(0.35, 1e-9));
    });

    test('below minimum samples returns null', () {
      expect(
        completionPartnerLift(
          ownDone: due.take(3).toSet(),
          partnerDone: due.take(3).toSet(),
          dueDays: due.take(9).toSet(),
        ),
        isNull,
      );
      expect(
        completionPartnerLift(
          ownDone: due.take(9).toSet(),
          partnerDone: due.take(4).toSet(),
          dueDays: due,
        ),
        isNull,
      );
    });
  });
}
