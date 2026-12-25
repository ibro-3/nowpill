import 'package:flutter_test/flutter_test.dart';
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

  group('Daylio CSV', () {
    test('parses the 8-column export', () {
      const csv =
          'full_date,date,weekday,time,mood,activities,note_title,note\n'
          '2022-10-26,October 26,Wednesday,10:00 PM,captivated,'
          'at the office | board game,Work day,Shipped the importer\n';
      final entries = parseDaylioCsv(csv);
      expect(entries.single.date, '2022-10-26');
      expect(entries.single.moodLabel, 'captivated');
      expect(entries.single.activities, ['at the office', 'board game']);
      expect(entries.single.noteTitle, 'Work day');
      expect(entries.single.note, 'Shipped the importer');
    });

    test('parses the legacy 6-column export', () {
      // Legacy shape: year,date,time,mood,activities,note where `date` is
      // "Month day". Pinned: build the date as year + parsed month/day;
      // unparsable dates drop the row.
      const csv =
          'year,date,time,mood,activities,note\n'
          '2021,October 26,09:00 AM,happy,run | read,Morning log\n'
          '2021,not-a-date,09:00 AM,happy,run,dropped\n';
      final entries = parseDaylioCsv(csv);
      expect(entries, hasLength(1));
      expect(entries.single.date, '2021-10-26');
      expect(entries.single.activities, ['run', 'read']);
    });

    test('maps known mood labels and never fabricates scores', () {
      expect(daylioMoodScore('happy'), greaterThanOrEqualTo(4));
      expect(daylioMoodScore('awful'), lessThanOrEqualTo(2));
      expect(daylioMoodScore('sparklejoy'), isNull);
      expect(daylioMoodScore(null), isNull);
    });

    test('throws FormatException on unknown headers', () {
      expect(() => parseDaylioCsv('foo,bar\n1,2\n'), throwsFormatException);
    });
  });

  group('HabitKit JSON', () {
    test('maps habits and completions leniently', () {
      const json = '''
      {"formatVersion":2,
       "habits":[{"id":"h1","name":"Read"},{"id":"h2","name":"Run"}],
       "completions":[
         {"habit_id":"h1","day":"2026-12-24","count":1,"note":"10 pages"},
         {"habitId":"h2","date":"2026-12-24","amount":0,"note":"skip day"},
         {"habitId":"h2","date":"2026-12-25","amount":5}
       ]}
      ''';
      final rows = parseHabitKitJson(json);
      expect(rows.map((r) => '${r.habitName}|${r.date}|${r.value}').toList(), [
        'Read|2026-12-24|1.0',
        'Run|2026-12-24|null',
        'Run|2026-12-25|5.0',
      ]);
      expect(rows.first.note, '10 pages');
      expect(rows[1].note, 'skip day');
    });

    test('drops zero-amount completions without a note', () {
      const json =
          '{"habits":[{"id":"h1","name":"Read"}],'
          '"completions":[{"habitId":"h1","date":"2026-12-24","amount":0}]}';
      expect(parseHabitKitJson(json), isEmpty);
    });

    test('accepts integer epoch-millis dates', () {
      final millis = DateTime.utc(2026, 12, 24).millisecondsSinceEpoch;
      final json =
          '{"habits":[{"id":"h1","name":"Read"}],'
          '"completions":[{"habitId":"h1","date":$millis,"amount":1}]}';
      final rows = parseHabitKitJson(json);
      expect(rows.single.date, '2026-12-24');
    });

    test('throws FormatException without habits/completions', () {
      expect(() => parseHabitKitJson('{"foo":1}'), throwsFormatException);
    });
  });

  group('format detection', () {
    test('detects each supported format and rejects unknown files', () {
      expect(
        detectHabitImportFormat('habit,date,value\nX,2026-01-01,1'),
        HabitImportFormat.nowpillLong,
      );
      expect(
        detectHabitImportFormat('Date,Meditate\n2026-01-01,YES_MANUAL'),
        HabitImportFormat.loopWide,
      );
      expect(
        detectHabitImportFormat('Habit;Date;Total log;Unit;Status;Habit ID\n'),
        HabitImportFormat.habitifyCsv,
      );
      expect(
        detectHabitImportFormat(
          'full_date,date,weekday,time,mood,activities,note_title,note\n',
        ),
        HabitImportFormat.daylioCsv,
      );
      expect(
        detectHabitImportFormat('{"habits":[],"completions":[]}'),
        HabitImportFormat.habitKitJson,
      );
      expect(
        () => detectHabitImportFormat('totally,unknown\n1,2\n'),
        throwsFormatException,
      );
    });

    test(
      'empty or whitespace content throws FormatException, not StateError',
      () {
        expect(() => detectHabitImportFormat(''), throwsFormatException);
        expect(() => detectHabitImportFormat('   \n  '), throwsFormatException);
      },
    );
  });
}
