import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/enums.dart';
import 'connection.dart';
import 'converters.dart';
import 'daos/chat_notes_dao.dart';
import 'daos/habits_dao.dart';
import 'tables.dart';

part 'app_database.g.dart';

/// The NowPill local database. Offline-first; all feature data lives here.
///
/// DB schema version 11 (habit-only; the export/sync envelope schema is a
/// separate axis and stays v10 — see `kExportSchemaVersion` in
/// export_service.dart: the twin column rides inside habit rows).
/// v11 only adds `stack_after_habit_uuid` to DBs created by interim v10
/// builds of this branch (their habits table lacks the column and, sitting
/// at user_version 10, no migration would ever run for them — no shipped
/// users). v10 adds interval/monthly schedule fields, habit skips, stacking
/// links, and routine time blocks; v9 drops the task tables; earlier
/// versions are historical — v3 sync identity, v4 measurable habits, v6 quit
/// habits + vacations, v7 routines + scoped vacations, v8 personal chat.
/// Foreign keys are enabled in [migration] so cascade deletes (checkins,
/// freezes, skips) work.
@DriftDatabase(
  tables: [
    Routines,
    Habits,
    HabitCheckins,
    HabitFreezes,
    HabitSkips,
    HabitRelapses,
    VacationPeriods,
    VacationScopes,
    ChatNotes,
    Tombstones,
  ],
  daos: [HabitsDao, ChatNotesDao],
)
class AppDatabase extends _$AppDatabase {
  /// Opens the platform-appropriate persistent connection.
  AppDatabase({this.deviceId = 'local'}) : super(_open());

  /// Opens with an explicit executor (used by tests with in-memory databases).
  AppDatabase.withExecutor(super.executor, {this.deviceId = 'local'});

  /// Identifies this device in tombstones and sync envelopes. The real app
  /// injects a persisted id (Phase 19); tests default to `local`.
  final String deviceId;

  @override
  int get schemaVersion => 11;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        // v0.2.0: manual freeze mode. Existing habits default to auto (0), so
        // their derived streaks are unchanged.
        await m.addColumn(habits, habits.freezeMode);
        await m.createTable(habitFreezes);
      }
      if (from < 3) {
        await _migrateToV3(m);
      }
      if (from < 4) {
        // v0.3.0 measurable habits. Null target = classic habit; null amount
        // = full completion, so existing streaks are unchanged.
        await m.addColumn(habits, habits.targetAmount);
        await m.addColumn(habitCheckins, habitCheckins.amount);
      }
      if (from < 6) {
        await _migrateToV6(m);
      }
      if (from < 7) {
        await _migrateToV7(m);
      }
      if (from < 8) {
        await _migrateToV8(m);
      }
      if (from < 9) {
        await _migrateToV9();
      }
      if (from < 10) {
        await _migrateToV10(m);
      }
      if (from < 11) {
        await _migrateToV11(m);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// v0.6.0 quit habits + planned vacation. Existing habits keep kind 0
  /// (build), so every derived streak is byte-identical to v5.
  Future<void> _migrateToV6(Migrator m) async {
    if (!await _tableExists('habit_relapses')) {
      await m.createTable(habitRelapses);
    }
    if (!await _tableExists('vacation_periods')) {
      await m.createTable(vacationPeriods);
    }
    if (await _tableExists('habits') &&
        !await _columnExists('habits', 'kind')) {
      await m.addColumn(habits, habits.kind);
    }
  }

  /// v0.7.0 routines + scoped vacation. Existing vacations get allHabits=true
  /// (their v6 meaning); existing habits are Unrouted.
  Future<void> _migrateToV7(Migrator m) async {
    if (!await _tableExists('routines')) {
      await m.createTable(routines);
    }
    if (!await _tableExists('vacation_scopes')) {
      await m.createTable(vacationScopes);
    }
    if (await _tableExists('habits')) {
      if (!await _columnExists('habits', 'routine_id')) {
        await m.addColumn(habits, habits.routineId);
      }
      if (!await _columnExists('habits', 'routine_uuid')) {
        await m.addColumn(habits, habits.routineUuid);
      }
    }
    if (await _tableExists('vacation_periods') &&
        !await _columnExists('vacation_periods', 'all_habits')) {
      await m.addColumn(vacationPeriods, vacationPeriods.allHabits);
    }
  }

  /// v0.10.0 personal chat. A new standalone table needs no backfill; the
  /// existence guard keeps upgrades from hand-built partial test schemas safe.
  Future<void> _migrateToV8(Migrator m) async {
    if (!await _tableExists('chat_notes')) {
      await m.createTable(chatNotes);
    }
  }

  /// Habit-only (schema v9): tasks and their satellites are dropped. The
  /// tables were only ever used by the removed Tasks feature; alpha has no
  /// installed base to preserve. FK-safe order: children before parents.
  Future<void> _migrateToV9() async {
    for (final name in [
      'task_tags',
      'subtasks',
      'tasks',
      'task_lists',
      'tags',
    ]) {
      if (await _tableExists(name)) {
        await customStatement('DROP TABLE "$name"');
      }
    }
    // Their tombstones are dead weight now: nothing can resurrect a task row,
    // and v9 backups/sync files should not carry the uuids forever.
    if (await _tableExists('tombstones')) {
      await customStatement(
        "DELETE FROM tombstones WHERE source_table IN ('tasks', 'subtasks', 'task_lists', 'tags', 'task_tags')",
      );
    }
  }

  /// Schema v10: interval/monthly schedule fields, explicit skips, stacking
  /// links, and routine time blocks. Existing habits keep their classic
  /// schedules (interval/target/stack fields null, stackDelayMinutes 0) and
  /// routines stay unblocked (null start/end), so every derived streak is
  /// byte-identical to v9.
  Future<void> _migrateToV10(Migrator m) async {
    if (!await _tableExists('habit_skips')) {
      await m.createTable(habitSkips);
    }
    if (await _tableExists('habits')) {
      if (!await _columnExists('habits', 'interval_days')) {
        await m.addColumn(habits, habits.intervalDays);
      }
      if (!await _columnExists('habits', 'target_per_month')) {
        await m.addColumn(habits, habits.targetPerMonth);
      }
      if (!await _columnExists('habits', 'stack_after_habit_id')) {
        await m.addColumn(habits, habits.stackAfterHabitId);
      }
      if (!await _columnExists('habits', 'stack_after_habit_uuid')) {
        await m.addColumn(habits, habits.stackAfterHabitUuid);
      }
      if (!await _columnExists('habits', 'stack_delay_minutes')) {
        await m.addColumn(habits, habits.stackDelayMinutes);
      }
    }
    if (await _tableExists('routines')) {
      if (!await _columnExists('routines', 'start_minute')) {
        await m.addColumn(routines, routines.startMinute);
      }
      if (!await _columnExists('routines', 'end_minute')) {
        await m.addColumn(routines, routines.endMinute);
      }
    }
  }

  /// DB schema v11 (export/sync envelope stays v10): interim v10 builds of
  /// this branch created DBs at user_version 10 whose habits table lacks
  /// `stack_after_habit_uuid` (added after those DBs were created), and
  /// `_migrateToV10` never runs again for them (`from < 10` is false), so
  /// every habits query selecting the twin would fail until the DB is wiped.
  /// Guarded add here (also safe for from<10 upgraders, where `_migrateToV10`
  /// already added it). No shipped users.
  Future<void> _migrateToV11(Migrator m) async {
    if (await _tableExists('habits') &&
        !await _columnExists('habits', 'stack_after_habit_uuid')) {
      await m.addColumn(habits, habits.stackAfterHabitUuid);
    }
  }

  Future<bool> _tableExists(String name) async {
    final rows = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: [Variable.withString(name)],
    ).get();
    return rows.isNotEmpty;
  }

  Future<bool> _columnExists(String table, String column) async {
    final rows = await customSelect('PRAGMA table_info("$table")').get();
    return rows.any((r) => r.read<String>('name') == column);
  }

  /// v0.3.0 sync identity. Every row gains a uuid + updatedAt; child rows gain
  /// parent uuid references; deletes are tracked in [Tombstones]. Existing
  /// rows are backfilled: uuids are fresh, updatedAt seeds from createdAt,
  /// and parent uuids are resolved from the local integer FKs. (The task
  /// tables that also existed at v3 are dropped at v9 without backfill.)
  Future<void> _migrateToV3(Migrator m) async {
    const uuid = Uuid();

    Future<bool> tableExists(String name) async {
      final rows = await customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
        variables: [Variable.withString(name)],
      ).get();
      return rows.isNotEmpty;
    }

    Future<bool> columnExists(String table, String column) async {
      final rows = await customSelect('PRAGMA table_info($table)').get();
      return rows.any((r) => r.read<String>('name') == column);
    }

    // A table needs the identity upgrade only if it exists and predates v3
    // (no uuid column). Tables created fresh during this upgrade — e.g.
    // habit_freezes via the v1→v2 step — already carry the v3 columns.
    Future<bool> needsIdentity(String name) async =>
        await tableExists(name) && !await columnExists(name, 'uuid');

    Future<void> addIdentity(String sqlName) async {
      await customStatement(
        "ALTER TABLE $sqlName ADD COLUMN uuid TEXT NOT NULL DEFAULT ''",
      );
      await customStatement(
        'ALTER TABLE $sqlName ADD COLUMN updated_at INTEGER NOT NULL DEFAULT 0',
      );
      const keyColumn = 'id';
      final rows = await customSelect('SELECT $keyColumn AS k FROM $sqlName')
          .get();
      for (final row in rows) {
        await customStatement(
          'UPDATE $sqlName SET uuid = ? WHERE $keyColumn = ?',
          [uuid.v4(), row.read<int>('k')],
        );
      }
      await customStatement(
        'CREATE UNIQUE INDEX idx_${sqlName}_uuid ON $sqlName (uuid)',
      );
    }

    if (await needsIdentity('habits')) {
      await addIdentity('habits');
      await customStatement('UPDATE habits SET updated_at = created_at');
    }

    if (await needsIdentity('habit_checkins')) {
      await addIdentity('habit_checkins');
      await customStatement(
        "ALTER TABLE habit_checkins ADD COLUMN habit_uuid TEXT NOT NULL DEFAULT ''",
      );
      await customStatement(
        'UPDATE habit_checkins SET habit_uuid = '
        '(SELECT uuid FROM habits WHERE habits.id = habit_checkins.habit_id)',
      );
      // Check-ins have no timestamp column; the local day is the best proxy.
      await customStatement(
        'UPDATE habit_checkins SET updated_at = '
        "CAST(strftime('%s', date || 'T12:00:00Z') AS INTEGER) * 1000",
      );
    }

    if (await needsIdentity('habit_freezes')) {
      await addIdentity('habit_freezes');
      await customStatement(
        "ALTER TABLE habit_freezes ADD COLUMN habit_uuid TEXT NOT NULL DEFAULT ''",
      );
      await customStatement(
        'UPDATE habit_freezes SET habit_uuid = '
        '(SELECT uuid FROM habits WHERE habits.id = habit_freezes.habit_id), '
        'updated_at = created_at',
      );
    }

    await m.createTable(tombstones);
  }

  static QueryExecutor _open() {
    return LazyDatabase(() async {
      return openConnection();
    });
  }
}
