import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/date_utils.dart';

void main() {
  group('formatDate / parseDate', () {
    test('formats with zero padding', () {
      expect(formatDate(DateTime(2026, 1, 5)), '2026-01-05');
      expect(formatDate(DateTime(2026, 11, 22)), '2026-11-22');
    });

    test('round-trips', () {
      final day = DateTime(2026, 11, 22);
      expect(parseDate(formatDate(day)), day);
    });

    test('parseDate rejects overflow', () {
      expect(() => parseDate('2026-02-30'), throwsFormatException);
      expect(() => parseDate('2026-13-01'), throwsFormatException);
    });

    test('parseDate rejects malformed strings', () {
      expect(() => parseDate('2026-11'), throwsFormatException);
      expect(() => parseDate('not-a-date'), throwsFormatException);
    });
  });

  group('day arithmetic', () {
    test('nextDay crosses month boundary', () {
      expect(nextDay(DateTime(2026, 1, 31)), DateTime(2026, 2, 1));
    });

    test('nextDay crosses year boundary', () {
      expect(nextDay(DateTime(2026, 12, 31)), DateTime(2027, 1, 1));
    });

    test('previousDay crosses month boundary', () {
      expect(previousDay(DateTime(2026, 3, 1)), DateTime(2026, 2, 28));
    });

    test('daysBetween ignores time of day', () {
      final a = DateTime(2026, 11, 22, 23, 59);
      final b = DateTime(2026, 11, 23, 0, 1);
      expect(daysBetween(a, b), 1);
      expect(daysBetween(b, a), -1);
      expect(daysBetween(a, a), 0);
    });

    test('daysBetween same calendar day is 0 regardless of time', () {
      // Regression: Duration.inDays truncates toward zero, so a midnight due
      // date compared against a later "now" used to yield 0 for -11h and
      // misclassify due-today tasks as overdue.
      final midnight = DateTime(2026, 11, 23);
      final morning = DateTime(2026, 11, 23, 10, 45);
      expect(daysBetween(midnight, morning), 0);
      expect(daysBetween(morning, midnight), 0);
      final yesterday = DateTime(2026, 11, 22);
      expect(daysBetween(yesterday, morning), 1);
      expect(daysBetween(morning, yesterday), -1);
    });
  });

  group('startOfWeek', () {
    test('Monday is its own week start', () {
      // 2026-11-23 is a Monday.
      final monday = DateTime(2026, 11, 23);
      expect(monday.weekday, DateTime.monday);
      expect(startOfWeek(monday), monday);
    });

    test('Sunday maps back to Monday', () {
      // 2026-11-22 is a Sunday.
      final sunday = DateTime(2026, 11, 22);
      expect(sunday.weekday, DateTime.sunday);
      expect(startOfWeek(sunday), DateTime(2026, 11, 16));
    });

    test('does not slip a day across a DST transition', () {
      // US spring-forward is 2026-03-08 at 02:00; a Sunday-start week for
      // Monday 2026-03-09 spans the transition. Subtracting a Duration lands
      // on 2026-03-07 23:00 there. Run under TZ=America/New_York to exercise.
      expect(
        startOfWeek(DateTime(2026, 3, 9), firstWeekday: DateTime.sunday),
        DateTime(2026, 3, 8),
      );
    });

    test('honours a locale-resolved first weekday', () {
      // 2026-11-22 is a Sunday: a Sunday-start week begins on that day.
      expect(
        startOfWeek(DateTime(2026, 11, 22), firstWeekday: DateTime.sunday),
        DateTime(2026, 11, 22),
      );
      // A Saturday-start week reaches back six days.
      expect(
        startOfWeek(DateTime(2026, 11, 22), firstWeekday: DateTime.saturday),
        DateTime(2026, 11, 21),
      );
      expect(
        startOfWeek(DateTime(2026, 11, 23), firstWeekday: DateTime.sunday),
        DateTime(2026, 11, 22),
      );
    });
  });

  group('daysInMonth', () {
    test('February in a common year', () {
      expect(daysInMonth(2026, 2), 28);
    });

    test('February in a leap year', () {
      expect(daysInMonth(2028, 2), 29);
    });

    test('31-day month', () {
      expect(daysInMonth(2026, 1), 31);
    });

    test('30-day month', () {
      expect(daysInMonth(2026, 4), 30);
    });
  });
}
