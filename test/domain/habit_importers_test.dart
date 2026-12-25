import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/csv_table.dart';
import 'package:nowpill/domain/habit_importers.dart';

void main() {
  group('Habitify CSV', () {
    // Research-confirmed columns; date format unconfirmed, so the fixture
    // exercises the accepted formats.
    const sample =
        'Habit;Date;Total log;Unit;Status;Habit ID\n'
        'Run;2026-12-24;5.5;km;Completed;h1\n'
        'Run;2026-12-25;;times;Completed;h1\n'
        'Read;15/03/2026;;pages;Completed;h2\n'
        'Read;16/03/2026;;pages;Skipped;h2\n'
        'Read;17/03/2026;;pages;Failed;h2\n';

    test('maps completed rows and skips Skipped/Failed/empty-value rows', () {
      final rows = parseHabitifyCsv(sample);
      expect(rows.map((r) => '${r.habitName}|${r.date}|${r.value}').toList(), [
        'Run|2026-12-24|5.5',
        'Run|2026-12-25|1.0',
        'Read|2026-03-15|1.0',
      ]);
    });

    test('resolves ambiguous dates by value', () {
      // Pinned rule: first > 12 ⇒ dd/MM; second > 12 ⇒ MM/dd;
      // both ≤ 12 ⇒ MM/dd; neither parses ⇒ row dropped.
      final rows = parseHabitifyCsv(
        'Habit;Date;Total log;Unit;Status;Habit ID\n'
        'X;03/04/2026;;times;Completed;h\n'
        'Y;25/12/2026;;times;Completed;h\n'
        'Z;25/13/2026;;times;Completed;h\n',
      );
      expect(rows.map((r) => r.date).toList(), ['2026-03-04', '2026-12-25']);
    });

    test('throws FormatException without the Habit+Status header', () {
      expect(() => parseHabitifyCsv('a;b\n1;2\n'), throwsFormatException);
    });
  });
}
