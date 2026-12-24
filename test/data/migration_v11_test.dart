import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/schema_version.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:sqlite3/sqlite3.dart';

/// Schema v10 → v11 upgrade on a v10-shaped database: habits survive and
/// gain the new schedule/goal columns with defaults.
void main() {
  test('v10 database gains v11 habit columns with defaults', () async {
    final raw = sqlite3.openInMemory();
    raw.execute('PRAGMA foreign_keys = ON');
    raw.execute('PRAGMA user_version = 10');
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
        amount REAL, completed_at INTEGER, mood INTEGER,
        UNIQUE (habit_id, date)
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
    expect(habits.single.intervalDays, isNull);
    expect(habits.single.goalMode, GoalMode.atLeast);

    final repo = HabitRepository(db);
    final id = await repo.create(
      name: 'Vitamin D',
      color: 0xFF2DD4A8,
      scheduleType: HabitScheduleType.intervalDays,
      intervalDays: 3,
    );
    expect((await repo.getById(id))!.intervalDays, 3);
  });
}
