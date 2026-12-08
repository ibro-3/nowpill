import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/schedule.dart';
import 'package:nowpill/domain/streak_engine.dart';

void main() {
  group('everyNDays schedule', () {
    test(
      'every 3 days anchored Mon: due Mon/Thu/Sun, streak survives off-days',
      () {
        const s = HabitSchedule.everyNDays(3);
        final anchor = DateTime(2026, 12, 7); // a Monday
        expect(s.isDueOn(DateTime(2026, 12, 7), anchor: anchor), isTrue);
        expect(s.isDueOn(DateTime(2026, 12, 8), anchor: anchor), isFalse);
        expect(s.isDueOn(DateTime(2026, 12, 10), anchor: anchor), isTrue);
        expect(
          s.isDueOn(DateTime(2026, 12, 10)),
          isFalse,
        ); // no anchor, never silently due
      },
    );

    test('days before the anchor are never due', () {
      const s = HabitSchedule.everyNDays(2);
      final anchor = DateTime(2026, 11, 10);
      expect(s.isDueOn(DateTime(2026, 11, 8), anchor: anchor), isFalse);
      expect(s.isDueOn(DateTime(2026, 11, 10), anchor: anchor), isTrue);
      expect(s.isDueOn(DateTime(2026, 11, 12), anchor: anchor), isTrue);
    });

    test('anchor time-of-day is ignored (calendar days only)', () {
      const s = HabitSchedule.everyNDays(3);
      final anchor = DateTime(2026, 12, 7, 23, 30);
      expect(s.isDueOn(DateTime(2026, 12, 10, 0, 1), anchor: anchor), isTrue);
      expect(s.isDueOn(DateTime(2026, 12, 11), anchor: anchor), isFalse);
    });

    test('scheduleFromFields carries intervalDays', () {
      final s = scheduleFromFields(
        type: HabitScheduleType.everyNDays,
        intervalDays: 4,
      );
      expect(s.intervalDays, 4);
      expect(s.isDayBased, isTrue);
    });

    test('DST spring-forward does not shift interval due days', () {
      // EU DST starts 2026-03-29, US DST starts 2026-03-08. Due days must be
      // computed on calendar days (date-only difference), never 24h durations.
      const eu = HabitSchedule.everyNDays(3);
      final euAnchor = DateTime(2026, 3, 26);
      expect(eu.isDueOn(DateTime(2026, 3, 29), anchor: euAnchor), isTrue);
      expect(eu.isDueOn(DateTime(2026, 3, 30), anchor: euAnchor), isFalse);
      expect(eu.isDueOn(DateTime(2026, 4, 1), anchor: euAnchor), isTrue);

      const us = HabitSchedule.everyNDays(3);
      final usAnchor = DateTime(2026, 3, 5);
      expect(us.isDueOn(DateTime(2026, 3, 8), anchor: usAnchor), isTrue);
      expect(us.isDueOn(DateTime(2026, 3, 11), anchor: usAnchor), isTrue);
    });
  });

  group('everyNDays streak replay (anchor = startDate)', () {
    StreakResult replay(
      Set<String> checkins, {
      required DateTime start,
      required DateTime today,
      int every = 3,
    }) {
      return replayStreak(
        schedule: HabitSchedule.everyNDays(every),
        checkins: checkins,
        today: today,
        startDate: start,
      );
    }

    test('off-days are neutral: Mon/Thu/Sun completions streak to 3', () {
      final r = replay(
        {'2026-12-07', '2026-12-10', '2026-12-13'},
        start: DateTime(2026, 12, 7),
        today: DateTime(2026, 12, 13),
      );
      expect(r.currentStreak, 3);
      expect(r.completedDays, 3);
      expect(r.frozenDates, isEmpty);
    });

    test('a missed due day resets the streak', () {
      final r = replay(
        {'2026-12-07', '2026-12-13'},
        start: DateTime(2026, 12, 7),
        today: DateTime(2026, 12, 13),
      );
      expect(r.currentStreak, 1);
      expect(r.bestStreak, 1);
    });

    test('freeze bridges a missed interval day after earning a token', () {
      // Every 2 days from Nov 2: seven completions earn a token on Nov 14,
      // Nov 16 is missed (frozen), Nov 18 completes.
      final r = replay(
        {
          '2026-11-02', '2026-11-04', '2026-11-06', '2026-11-08',
          '2026-11-10', '2026-11-12', '2026-11-14',
          // 2026-11-16 missed -> frozen
          '2026-11-18',
        },
        start: DateTime(2026, 11, 2),
        today: DateTime(2026, 11, 18),
        every: 2,
      );
      expect(r.frozenDates, {'2026-11-16'});
      expect(r.tokens, 0);
      expect(r.currentStreak, 9);
    });

    test('skipped due day is neutral (no miss, no gain, no token spent)', () {
      final r = replayStreak(
        schedule: const HabitSchedule.everyNDays(2),
        checkins: {'2026-11-02', '2026-11-06'},
        today: DateTime(2026, 11, 6),
        startDate: DateTime(2026, 11, 2),
        skippedDates: {'2026-11-04'},
      );
      expect(r.currentStreak, 2);
      expect(r.frozenDates, isEmpty);
      expect(r.completedDays, 2);
    });
  });
}
