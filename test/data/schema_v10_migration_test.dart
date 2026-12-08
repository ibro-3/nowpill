import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:sqlite3/sqlite3.dart';

/// Schema v9 -> v10 upgrade on a database shaped like a real v9 install:
/// one routine, one habit, one check-in. The habit/routine rows must survive
/// byte-identical apart from the new columns (null, or the declared default
/// for stackDelayMinutes), and the new habit_skips table must exist and be
/// empty.
void main() {
  test(
    'v9 -> v10 preserves habits and adds skips/time-block columns',
    () async {
      final raw = sqlite3.openInMemory();
      raw.execute('PRAGMA foreign_keys = ON');
      raw.execute('PRAGMA user_version = 9');
      raw.execute('''
      CREATE TABLE routines (
        id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
        uuid TEXT NOT NULL UNIQUE, updated_at INTEGER NOT NULL DEFAULT 0,
        name TEXT NOT NULL UNIQUE, color INTEGER NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0
      )
    ''');
      raw.execute('''
      CREATE TABLE habits (
        id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
        uuid TEXT NOT NULL UNIQUE, updated_at INTEGER NOT NULL DEFAULT 0,
        name TEXT NOT NULL, notes TEXT,
        icon_key TEXT NOT NULL DEFAULT 'spark', color INTEGER NOT NULL,
        schedule_type INTEGER NOT NULL, weekdays TEXT, target_per_week INTEGER,
        reminder_time INTEGER, freeze_mode INTEGER NOT NULL DEFAULT 0,
        kind INTEGER NOT NULL DEFAULT 0,
        routine_id INTEGER REFERENCES routines (id) ON DELETE SET NULL,
        routine_uuid TEXT, target_amount REAL,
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
        amount REAL, UNIQUE (habit_id, date)
      )
    ''');

      raw.execute(
        "INSERT INTO routines (id, uuid, name, color) VALUES (1, 'r1', 'Morning', 1)",
      );
      raw.execute(
        'INSERT INTO habits (id, uuid, name, color, schedule_type, routine_id, '
        "routine_uuid, created_at) VALUES (1, 'h1', 'Meditate', 1, 0, 1, 'r1', 1000)",
      );
      raw.execute(
        'INSERT INTO habit_checkins (id, uuid, habit_id, habit_uuid, date) '
        "VALUES (1, 'c1', 1, 'h1', '2026-12-01')",
      );

      final db = AppDatabase.withExecutor(
        NativeDatabase.opened(raw, closeUnderlyingOnClose: true),
      );
      addTearDown(db.close);

      final version = await db
          .customSelect('PRAGMA user_version')
          .map((r) => r.data.values.first as int)
          .getSingle();
      expect(version, 10);

      final habit = (await db.select(db.habits).get()).single;
      expect(habit.name, 'Meditate');
      expect(habit.uuid, 'h1');
      expect(habit.intervalDays, isNull);
      expect(habit.targetPerMonth, isNull);
      expect(habit.stackAfterHabitId, isNull);
      expect(habit.stackAfterHabitUuid, isNull);
      expect(habit.stackDelayMinutes, 0);

      final routine = (await db.select(db.routines).get()).single;
      expect(routine.name, 'Morning');
      expect(routine.startMinute, isNull);
      expect(routine.endMinute, isNull);

      final checkins = await db.select(db.habitCheckins).get();
      expect(checkins.single.date, '2026-12-01');

      expect(await db.select(db.habitSkips).get(), isEmpty);
    },
  );
}
