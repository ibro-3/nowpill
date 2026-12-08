import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/habit_schedule.dart';
import 'package:nowpill/domain/habit_score.dart';

void main() {
  // 2026-11-16 is a Monday; 2026-11-22 is a Sunday.
  final start = DateTime(2026, 11, 16);
  final today = DateTime(2026, 11, 22);

  HabitScoreResult score(
    Set<String> checkins, {
    HabitSchedule schedule = const HabitSchedule.daily(),
    DateTime? at,
    DateTime? from,
    Set<String> paused = const {},
    Set<String> frozen = const {},
    HabitKind kind = HabitKind.build,
    Set<String> relapses = const {},
  }) => replayHabitScore(
    schedule: schedule,
    checkins: checkins,
    today: at ?? today,
    startDate: from ?? start,
    pausedDates: paused,
    frozenDates: frozen,
    kind: kind,
    relapses: relapses,
  );

  String d(int day) => '2026-11-${day.toString().padLeft(2, '0')}';

  group('day-based build habits', () {
    test('empty history scores zero', () {
      final r = score({});
      expect(r.score, 0);
      expect(r.completedDays, 0);
    });

    test('seven consecutive completions score high', () {
      final r = score({for (var i = 16; i <= 22; i++) d(i)});
      expect(r.score, inInclusiveRange(75, 90));
      expect(r.completedDays, 7);
      expect(r.scoredDays, 7);
    });

    test('today not yet checked does not decay', () {
      final six = {for (var i = 16; i <= 21; i++) d(i)};
      final asOfToday = score(six);
      final asOfYesterday = score(six, at: DateTime(2026, 11, 21));
      expect(asOfToday.score, closeTo(asOfYesterday.score, 0.001));
    });

    test('one elapsed miss decays by scoreMissDecay', () {
      final full = {for (var i = 16; i <= 22; i++) d(i)};
      final withMiss = {...full}..remove(d(20));
      final before = score(full, at: DateTime(2026, 11, 19));
      // As of the 21st the 20th is an elapsed miss: decay once, then the
      // 21st check-in gains again from the decayed value.
      final missed = replayHabitScore(
        schedule: const HabitSchedule.daily(),
        checkins: withMiss,
        today: DateTime(2026, 11, 21),
        startDate: start,
      );
      final through19 = score({
        d(16),
        d(17),
        d(18),
        d(19),
      }, at: DateTime(2026, 11, 19));
      final decayed = through19.score * scoreMissDecay;
      final expected = decayed + (100 - decayed) * scoreCompletionGain;
      expect(missed.score, closeTo(expected, 0.01));
      expect(before.score, greaterThan(missed.score));
    });

    test('paused miss is neutral', () {
      final checkins = {d(16), d(17), d(19)};
      final paused = score(checkins, paused: {d(18)});
      final allChecked = score({d(16), d(17), d(18), d(19)});
      expect(paused.score, lessThan(allChecked.score));
      final missed = score(checkins);
      expect(paused.score, greaterThan(missed.score));
    });

    test('frozen miss is neutral', () {
      final checkins = {d(16), d(17), d(19)};
      final frozen = score(checkins, frozen: {d(18)});
      final missed = score(checkins);
      expect(frozen.score, greaterThan(missed.score));
    });

    test('unscheduled weekday is neutral', () {
      // Mondays only: Tue-Sun misses never decay.
      final r = score({d(16)}, schedule: const HabitSchedule.weekdays([1]));
      final completedOnly = score(
        {d(16)},
        schedule: const HabitSchedule.weekdays([1]),
        at: DateTime(2026, 11, 16),
      );
      expect(r.score, closeTo(completedOnly.score, 0.001));
    });

    test('backfilling the miss restores the higher score', () {
      final withMiss = {d(16), d(17), d(19), d(20)};
      final backfilled = {...withMiss, d(18)};
      expect(score(backfilled).score, greaterThan(score(withMiss).score));
    });

    test('score stays within 0..100 over a long history', () {
      final checkins = <String>{};
      var day = start;
      while (!day.isAfter(today.add(const Duration(days: 365)))) {
        checkins.add(formatDate(day));
        day = nextDay(day);
      }
      final r = score(checkins, at: day);
      expect(r.score, lessThanOrEqualTo(100));
      expect(r.score, greaterThan(99));
    });
  });

  group('weekly-target habits', () {
    const weekly = HabitSchedule.weeklyTarget(3);

    test('a met week gains, individual off-days do not decay', () {
      // Week of Nov 16 (Mon): checked Mon/Wed/Fri = target met.
      final r = score({d(16), d(18), d(20)}, schedule: weekly);
      expect(r.score, greaterThan(0));
      expect(r.completedDays, 3);
    });

    test('an elapsed unmet week decays', () {
      final metWeek = score({d(16), d(18), d(20)}, schedule: weekly);
      // Replay with only the first week met, as of the Sunday after week 2.
      final later = replayHabitScore(
        schedule: weekly,
        checkins: {d(16), d(18), d(20)},
        today: DateTime(2026, 12, 6),
        startDate: start,
      );
      expect(later.score, lessThan(metWeek.score));
    });

    test('current unmet week is neutral', () {
      final week1Only = {d(16), d(18), d(20)};
      final atSunday = replayHabitScore(
        schedule: weekly,
        checkins: week1Only,
        today: DateTime(2026, 11, 22),
        startDate: start,
      );
      final atMondayNext = replayHabitScore(
        schedule: weekly,
        checkins: week1Only,
        today: DateTime(2026, 11, 23),
        startDate: start,
      );
      // Week 2 just started (unmet, current) — still neutral on its Monday.
      expect(atMondayNext.score, greaterThanOrEqualTo(atSunday.score - 0.001));
    });
  });

  group('quit habits', () {
    test('clean days gain like completions', () {
      final r = score({}, kind: HabitKind.quit);
      expect(r.score, greaterThan(0));
      expect(r.completedDays, 7);
    });

    test('a relapse decays strongly', () {
      final clean = score({}, kind: HabitKind.quit);
      final relapsed = score({}, kind: HabitKind.quit, relapses: {d(22)});
      expect(relapsed.score, lessThan(clean.score * 0.6));
    });

    test('rebuild after relapse', () {
      final r = replayHabitScore(
        schedule: const HabitSchedule.daily(),
        checkins: const {},
        today: DateTime(2026, 12, 6),
        startDate: start,
        kind: HabitKind.quit,
        relapses: {d(18)},
      );
      expect(r.score, greaterThan(50));
    });
  });
}
