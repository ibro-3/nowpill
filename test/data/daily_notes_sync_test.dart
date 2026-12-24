import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/export_service.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('daily notes round-trip through a v17 envelope', () async {
    final db = AppDatabase.withExecutor(
      NativeDatabase.memory(),
      deviceId: 'devA',
    );
    addTearDown(db.close);
    await db.dailyNotesDao.upsert(
      date: '2026-12-24',
      mood: 3,
      note: 'Steady day',
    );

    final envelope = await ExportService(db).collect();
    final json = envelope.toJson();
    expect(json['schemaVersion'], 17);
    expect((json['data']! as Map)['dailyNotes'], hasLength(1));

    final other = AppDatabase.withExecutor(
      NativeDatabase.memory(),
      deviceId: 'devB',
    );
    addTearDown(other.close);
    await ExportService(other).applyMerged(json);
    final imported = await other.dailyNotesDao.forDate('2026-12-24');
    expect(imported?.mood, 3);
    expect(imported?.note, 'Steady day');
  });

  test('v16 import without dailyNotes succeeds', () async {
    final db = AppDatabase.withExecutor(
      NativeDatabase.memory(),
      deviceId: 'devA',
    );
    addTearDown(db.close);

    final json = (await ExportService(db).collect()).toJson();
    json['schemaVersion'] = 16;
    (json['data']! as Map).remove('dailyNotes');

    final other = AppDatabase.withExecutor(
      NativeDatabase.memory(),
      deviceId: 'devB',
    );
    addTearDown(other.close);
    final parsed = ExportEnvelope.fromJson(json);
    await ExportService(other).applyMerged(parsed.toJson());
    expect(await other.dailyNotesDao.watchAll().first, isEmpty);
  });
}
