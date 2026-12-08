import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/csv_table.dart';

void main() {
  group('parseCsv', () {
    test('quoted commas, escaped quotes and CRLF', () {
      final rows = parseCsv(
        'habit,date,note\r\n'
        '"Foo, Bar",2026-12-01,"Sick ""really"""\r\n'
        'Run,2026-12-02,\r\n',
      );

      expect(rows, hasLength(3));
      expect(rows[1], ['Foo, Bar', '2026-12-01', 'Sick "really"']);
      expect(rows[2], ['Run', '2026-12-02', '']);
    });

    test('strips a BOM and trailing blank lines', () {
      final rows = parseCsv('\uFEFFa,b\n1,2\n\n');
      expect(rows, [
        ['a', 'b'],
        ['1', '2'],
      ]);
    });
  });

  group('parseHabitCsv long format', () {
    test('maps NowPill columns including mood and timestamp', () {
      final rows = parseHabitCsv(
        'habit,date,value,mood,completed_at\n'
        'Read,2026-12-01,10,4,2026-12-01T07:30:00.000Z\n'
        'Run,2026-12-02,,,',
      );

      expect(rows, hasLength(2));
      expect(rows[0].habitName, 'Read');
      expect(rows[0].date, '2026-12-01');
      expect(rows[0].value, 10);
      expect(rows[0].mood, 4);
      expect(rows[0].completedAt, DateTime.utc(2026, 12, 1, 7, 30));
      expect(rows[1].value, isNull);
      expect(rows[1].mood, isNull);
    });
  });

  group('parseHabitCsv Loop wide format', () {
    test('YES_* done, NO/UNKNOWN skipped, numerics are amounts', () {
      final rows = parseHabitCsv(
        'Date,Meditate,Reading,Water,\n'
        '2026-12-01,YES_MANUAL,NO,3,\n'
        '2026-12-02,UNKNOWN,YES_AUTO,0,\n',
      );

      expect(
        rows.map((r) => '${r.habitName}@${r.date}'),
        containsAll([
          'Meditate@2026-12-01',
          'Reading@2026-12-02',
          'Water@2026-12-01',
        ]),
      );
      expect(rows, hasLength(3));
      final water = rows.firstWhere((r) => r.habitName == 'Water');
      expect(water.value, 3);
      final meditate = rows.firstWhere((r) => r.habitName == 'Meditate');
      expect(meditate.value, isNull);
    });
  });

  test('unknown headers throw FormatException', () {
    expect(() => parseHabitCsv('a,b\n1,2'), throwsFormatException);
    expect(() => parseHabitCsv(''), throwsFormatException);
  });
}
