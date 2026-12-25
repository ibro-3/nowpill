import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/domain/schema_version.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('schema version is 17', () {
    expect(kSchemaVersion, 17);
  });

  test('v16 database upgrades to v17 with daily_notes', () async {
    final raw = sqlite3.openInMemory();
    raw.execute('PRAGMA user_version = 16');
    raw.execute('''
      CREATE TABLE habits (
        id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL, notes TEXT, icon_key TEXT NOT NULL DEFAULT 'spark',
        color INTEGER NOT NULL, schedule_type INTEGER NOT NULL, weekdays TEXT,
        target_per_week INTEGER, target_amount REAL, reminder_time INTEGER,
        freeze_mode INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL,
        archived_at INTEGER, sort_order INTEGER NOT NULL DEFAULT 0,
        uuid TEXT UNIQUE, updated_at INTEGER, routine_id INTEGER,
        interval_days INTEGER, month_day INTEGER, end_date INTEGER,
        goal_mode INTEGER, stacked_after_uuid TEXT, health_metric INTEGER,
        timed INTEGER NOT NULL DEFAULT 0
      )
    ''');
    // Minimal stubs for the other v16 tables so Drift's migration sees a v16 db.
    for (final name in [
      'habit_checkins',
      'habit_freezes',
      'habit_skips',
      'habit_relapses',
      'routines',
      'vacation_periods',
      'vacation_scopes',
      'chat_notes',
      'tombstones',
    ]) {
      raw.execute('CREATE TABLE $name (id INTEGER PRIMARY KEY)');
    }
    final db = AppDatabase.withExecutor(
      NativeDatabase.opened(raw, closeUnderlyingOnClose: true),
      deviceId: 'devA',
    );
    addTearDown(db.close);

    expect(db.schemaVersion, 17);
    final cols = await db.customSelect('PRAGMA table_info(daily_notes)').get();
    expect(cols.map((r) => r.read<String>('name')).toSet(), {
      'id',
      'uuid',
      'updated_at',
      'date',
      'mood',
      'note',
    });
  });

  test(
    'concurrent upserts for the same new date do not violate uniqueness',
    () async {
      final db = AppDatabase.withExecutor(
        NativeDatabase.memory(),
        deviceId: 'devA',
      );
      addTearDown(db.close);

      // Both upserts race on the same missing row: without serialization the
      // second INSERT would violate UNIQUE(daily_notes.date).
      await Future.wait([
        db.dailyNotesDao.upsert(date: '2026-12-24', mood: 4),
        db.dailyNotesDao.upsert(date: '2026-12-24', mood: 5, note: 'second'),
      ]);

      final rows = await db.dailyNotesDao.watchAll().first;
      expect(rows, hasLength(1));
    },
  );

  test(
    'upsert replaces one row per date and delete writes a tombstone',
    () async {
      final db = AppDatabase.withExecutor(
        NativeDatabase.memory(),
        deviceId: 'devA',
      );
      addTearDown(db.close);

      await db.dailyNotesDao.upsert(
        date: '2026-12-24',
        mood: 4,
        note: 'Calm morning',
      );
      final first = await db.dailyNotesDao.forDate('2026-12-24');
      expect(first?.mood, 4);
      expect(first?.note, 'Calm morning');

      await db.dailyNotesDao.upsert(date: '2026-12-24', mood: 5, note: 'Great');
      final rows = await db.dailyNotesDao.watchAll().first;
      expect(rows, hasLength(1));
      expect(rows.single.mood, 5);
      expect(rows.single.uuid, first!.uuid);

      await db.dailyNotesDao.deleteForDate('2026-12-24');
      expect(await db.dailyNotesDao.forDate('2026-12-24'), isNull);
      final tomb = await (db.select(
        db.tombstones,
      )..where((t) => t.sourceTable.equals('dailyNotes'))).get();
      expect(tomb, hasLength(1));
    },
  );
}
