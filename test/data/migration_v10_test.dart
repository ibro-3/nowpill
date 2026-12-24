import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/schema_version.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:sqlite3/sqlite3.dart';

/// Schema v9 → v10 upgrade on a database shaped like a real v9 install:
/// habit + check-in data must survive, gain the new nullable columns, and
/// the skip-days table must appear.
void main() {
  test('v9 database gains completedAt/mood and habit_skips', () async {
    final raw = sqlite3.openInMemory();
    raw.execute('PRAGMA foreign_keys = ON');
    raw.execute('PRAGMA user_version = 9');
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
        created_at INTEGER NOT NULL, archived_at INTEGER,
        sort_order INTEGER NOT NULL DEFAULT 0
      )
    ''');
    raw.execute('''
      CREATE TABLE habit_checkins (
        id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
        uuid TEXT NOT NULL UNIQUE, updated_at INTEGER NOT NULL DEFAULT 0,
        habit_id INTEGER NOT NULL REFERENCES habits (id) ON DELETE CASCADE,
        habit_uuid TEXT NOT NULL, date TEXT NOT NULL, note TEXT,
        amount REAL,
        UNIQUE (habit_id, date)
      )
    ''');
    raw.execute(
      'INSERT INTO habits (id, uuid, name, color, schedule_type, created_at) '
      'VALUES (1, \'h1\', \'Meditate\', 1, 0, 1000)',
    );
    raw.execute(
      'INSERT INTO habit_checkins (id, uuid, habit_id, habit_uuid, date) '
      'VALUES (1, \'c1\', 1, \'h1\', \'2026-12-07\')',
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

    final checkins = await db.select(db.habitCheckins).get();
    expect(checkins.single.mood, isNull);
    expect(checkins.single.completedAt, isNull);

    final habits = HabitRepository(db);
    expect(await habits.skipDay(1, '2026-12-08'), greaterThan(0));
    expect(await habits.getSkips(1), hasLength(1));
  });
}
