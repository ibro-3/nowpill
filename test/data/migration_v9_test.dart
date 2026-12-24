import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/schema_version.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:sqlite3/sqlite3.dart';

/// Schema v8 → v9 upgrade on a database shaped like a real v8 install:
/// all five task tables present with FK enforcement on, habit data that must
/// survive, and task tombstones that must be pruned with their tables.
void main() {
  test('v8 database drops task tables, keeps habits + habit tombstones', () async {
    final raw = sqlite3.openInMemory();
    raw.execute('PRAGMA foreign_keys = ON');
    raw.execute('PRAGMA user_version = 8');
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
      CREATE TABLE task_lists (
        id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
        uuid TEXT NOT NULL UNIQUE, updated_at INTEGER NOT NULL DEFAULT 0,
        name TEXT NOT NULL UNIQUE, color INTEGER NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0
      )
    ''');
    raw.execute('''
      CREATE TABLE tasks (
        id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
        uuid TEXT NOT NULL UNIQUE, updated_at INTEGER NOT NULL DEFAULT 0,
        title TEXT NOT NULL, notes TEXT, due_at INTEGER,
        priority INTEGER NOT NULL DEFAULT 0, completed_at INTEGER,
        recurrence_rule TEXT, reminder_at INTEGER, created_at INTEGER NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0,
        list_id INTEGER REFERENCES task_lists (id) ON DELETE SET NULL,
        list_uuid TEXT
      )
    ''');
    raw.execute('''
      CREATE TABLE subtasks (
        id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
        uuid TEXT NOT NULL UNIQUE, updated_at INTEGER NOT NULL DEFAULT 0,
        task_id INTEGER NOT NULL REFERENCES tasks (id) ON DELETE CASCADE,
        task_uuid TEXT NOT NULL DEFAULT '', title TEXT NOT NULL,
        done INTEGER NOT NULL DEFAULT 0, position INTEGER NOT NULL DEFAULT 0
      )
    ''');
    raw.execute('''
      CREATE TABLE tags (
        id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
        uuid TEXT NOT NULL UNIQUE, updated_at INTEGER NOT NULL DEFAULT 0,
        name TEXT NOT NULL UNIQUE, color INTEGER NOT NULL
      )
    ''');
    raw.execute('''
      CREATE TABLE task_tags (
        uuid TEXT NOT NULL UNIQUE, updated_at INTEGER NOT NULL DEFAULT 0,
        task_id INTEGER NOT NULL REFERENCES tasks (id) ON DELETE CASCADE,
        tag_id INTEGER NOT NULL REFERENCES tags (id) ON DELETE CASCADE,
        task_uuid TEXT NOT NULL DEFAULT '', tag_uuid TEXT NOT NULL DEFAULT '',
        PRIMARY KEY (task_id, tag_id)
      )
    ''');
    raw.execute('''
      CREATE TABLE tombstones (
        id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
        uuid TEXT NOT NULL, source_table TEXT NOT NULL,
        deleted_at INTEGER NOT NULL, device_id TEXT NOT NULL
      )
    ''');

    raw.execute(
      "INSERT INTO routines (id, uuid, name, color) VALUES (1, 'r1', 'Morning', 1)",
    );
    raw.execute(
      'INSERT INTO habits (id, uuid, name, color, schedule_type, routine_id, created_at) '
      "VALUES (1, 'h1', 'Meditate', 1, 0, 1, 1000)",
    );
    raw.execute(
      "INSERT INTO task_lists (id, uuid, name, color) VALUES (1, 'l1', 'Home', 1)",
    );
    raw.execute(
      'INSERT INTO tasks (id, uuid, title, created_at, list_id) '
      "VALUES (1, 't1', 'Pay rent', 1000, 1)",
    );
    raw.execute(
      "INSERT INTO subtasks (id, uuid, task_id, title) VALUES (1, 's1', 1, 'Step')",
    );
    raw.execute(
      "INSERT INTO tags (id, uuid, name, color) VALUES (1, 'tag1', 'home', 1)",
    );
    raw.execute(
      "INSERT INTO task_tags (uuid, task_id, tag_id) VALUES ('link1', 1, 1)",
    );
    raw.execute(
      'INSERT INTO tombstones (uuid, source_table, deleted_at, device_id) VALUES '
      "('dead-task', 'tasks', 100, 'old'), "
      "('dead-link', 'task_tags', 100, 'old'), "
      "('dead-habit', 'habits', 100, 'old')",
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

    final surviving = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN "
          "('tasks', 'subtasks', 'task_lists', 'tags', 'task_tags')",
        )
        .get();
    expect(surviving, isEmpty);

    final habits = await db.select(db.habits).get();
    expect(habits.single.name, 'Meditate');
    expect(habits.single.uuid, 'h1');

    final tombstones = await db.select(db.tombstones).get();
    expect(tombstones.map((t) => t.uuid), ['dead-habit']);
  });
}
