import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/schema_version.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:sqlite3/sqlite3.dart';

/// Schema v11 → v12 upgrade: habits survive and gain the stacking column.
void main() {
  test('v11 database gains stacked_after_uuid', () async {
    final raw = sqlite3.openInMemory();
    raw.execute('PRAGMA foreign_keys = ON');
    raw.execute('PRAGMA user_version = 11');
    raw.execute('''
      CREATE TABLE habits (
        id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
        uuid TEXT NOT NULL UNIQUE, updated_at INTEGER NOT NULL DEFAULT 0,
        name TEXT NOT NULL, notes TEXT,
        icon_key TEXT NOT NULL DEFAULT 'spark', color INTEGER NOT NULL,
        schedule_type INTEGER NOT NULL, weekdays TEXT, target_per_week INTEGER,
        reminder_time INTEGER, freeze_mode INTEGER NOT NULL DEFAULT 0,
        kind INTEGER NOT NULL DEFAULT 0,
        routine_id INTEGER, routine_uuid TEXT, target_amount REAL,
        interval_days INTEGER, month_day INTEGER, end_date TEXT,
        goal_mode INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL, archived_at INTEGER,
        sort_order INTEGER NOT NULL DEFAULT 0
      )
    ''');
    raw.execute(
      'INSERT INTO habits (id, uuid, name, color, schedule_type, created_at) '
      'VALUES (1, \'h1\', \'Meditate\', 1, 0, 1000)',
    );

    final db = AppDatabase.withExecutor(
      NativeDatabase.opened(raw, closeUnderlyingOnClose: true),
    );
    addTearDown(db.close);

    final version = await db
        .customSelect('PRAGMA user_version')
        .map((r) => r.data.values.first as int)
        .getSingle();
    expect(version, kSchemaVersion);

    final habits = await db.select(db.habits).get();
    expect(habits.single.name, 'Meditate');
    expect(habits.single.stackedAfterUuid, isNull);
  });
}
