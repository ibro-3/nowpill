import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/schedule.dart';

void main() {
  group('HabitSchedule.isDueOn', () {
    test('daily is due every day', () {
      const s = HabitSchedule.daily();
      for (var d = 16; d <= 22; d++) {
        expect(s.isDueOn(DateTime(2026, 11, d)), isTrue);
      }
    });

    test('weekdays due only on listed days', () {
      // Mon/Wed/Fri = 1/3/5. 2026-11-16 is Monday.
      const s = HabitSchedule.weekdays([1, 3, 5]);
      expect(s.isDueOn(DateTime(2026, 11, 16)), isTrue); // Mon
      expect(s.isDueOn(DateTime(2026, 11, 17)), isFalse); // Tue
      expect(s.isDueOn(DateTime(2026, 11, 18)), isTrue); // Wed
      expect(s.isDueOn(DateTime(2026, 11, 19)), isFalse); // Thu
      expect(s.isDueOn(DateTime(2026, 11, 20)), isTrue); // Fri
      expect(s.isDueOn(DateTime(2026, 11, 21)), isFalse); // Sat
      expect(s.isDueOn(DateTime(2026, 11, 22)), isFalse); // Sun
    });

    test('weeklyTarget is due any day', () {
      const s = HabitSchedule.weeklyTarget(3);
      expect(s.isDueOn(DateTime(2026, 11, 21)), isTrue);
      expect(s.isDueOn(DateTime(2026, 11, 22)), isTrue);
    });

    test('isDayBased distinguishes weeklyTarget', () {
      expect(const HabitSchedule.daily().isDayBased, isTrue);
      expect(const HabitSchedule.weekdays([1]).isDayBased, isTrue);
      expect(const HabitSchedule.weeklyTarget(3).isDayBased, isFalse);
    });

    test('everyNDays is day-based and due only on anchored interval days', () {
      const s = HabitSchedule.everyNDays(2);
      final anchor = DateTime(2026, 11, 16);
      expect(s.isDayBased, isTrue);
      expect(s.isDueOn(DateTime(2026, 11, 16), anchor: anchor), isTrue);
      expect(s.isDueOn(DateTime(2026, 11, 17), anchor: anchor), isFalse);
      expect(s.isDueOn(DateTime(2026, 11, 18), anchor: anchor), isTrue);
      // Without an anchor an interval habit is never silently due.
      expect(s.isDueOn(DateTime(2026, 11, 16)), isFalse);
    });

    test('monthlyTarget is due any day and not day-based', () {
      const s = HabitSchedule.monthlyTarget(10);
      expect(s.isDayBased, isFalse);
      expect(s.isDueOn(DateTime(2026, 11, 21)), isTrue);
      expect(s.isDueOn(DateTime(2026, 11, 22)), isTrue);
      expect(s.targetPerMonth, 10);
    });
  });
}
