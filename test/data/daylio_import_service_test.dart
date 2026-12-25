import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/daylio_import_service.dart';
import 'package:nowpill/data/repositories/daily_notes_repository.dart';

void main() {
  test('imports Daylio days into daily notes, merging same-date rows', () async {
    final db = AppDatabase.withExecutor(
      NativeDatabase.memory(),
      deviceId: 'devA',
    );
    addTearDown(db.close);
    final service = DaylioImportService(DailyNotesRepository(db));

    const csv =
        'full_date,date,weekday,time,mood,activities,note_title,note\n'
        '2026-12-24,December 24,Thursday,09:00 AM,happy,run | read,Title,Body\n'
        '2026-12-24,December 24,Thursday,09:00 PM,,extra,,\n';

    final result = await service.importDaylio(csv);
    expect(result.entriesImported, 1);
    expect(result.moodsMapped, 1);

    final note = await DailyNotesRepository(db).forDate('2026-12-24');
    expect(note?.mood, isNotNull);
    expect(note?.note, contains('run'));
    expect(note?.note, contains('extra'));
  });

  test('re-importing the same file is a no-op and never destroys text', () async {
    final db = AppDatabase.withExecutor(
      NativeDatabase.memory(),
      deviceId: 'devA',
    );
    addTearDown(db.close);
    final service = DaylioImportService(DailyNotesRepository(db));

    const csv =
        'full_date,date,weekday,time,mood,activities,note_title,note\n'
        '2026-12-24,December 24,Thursday,09:00 AM,happy,run | read,Title,Body\n'
        '2026-12-24,December 24,Thursday,09:00 PM,,extra,,\n';

    await service.importDaylio(csv);
    final before = await DailyNotesRepository(db).forDate('2026-12-24');

    final second = await service.importDaylio(csv);
    expect(second.entriesImported, 0);

    final after = await DailyNotesRepository(db).forDate('2026-12-24');
    expect(after?.mood, before?.mood);
    expect(after?.note, before?.note);
    expect(after?.note, contains('run'));
    expect(after?.note, contains('extra'));
  });
}
