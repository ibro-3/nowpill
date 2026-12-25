import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/enums.dart';
import '../../domain/schema_version.dart';
import 'connection.dart';
import 'converters.dart';
import 'daos/chat_notes_dao.dart';
import 'daos/daily_notes_dao.dart';
import 'daos/habits_dao.dart';
import 'tables.dart';

part 'app_database.g.dart';

/// The NowPill local database. Offline-first; all feature data lives here.
///
/// Schema version 17 (v17 adds standalone daily mood/journal entries; v16 adds
/// the timed goal flag on habits; v15 adds
/// voice-memo chat fields; v14 adds chat replies; v13 adds opt-in health auto
/// check-in; v12 adds habit stacking; v11 adds interval/monthly schedules,
/// end dates and goal modes; v10 adds check-in completion timestamps + mood
/// and explicit skip-days; v9 was habit-only — dropped the task tables;
/// earlier versions are historical — v3 sync identity, v4 measurable habits,
/// v6 quit habits + vacations, v7 routines + scoped vacations, v8 personal
/// chat).
/// Foreign keys are enabled in [migration] so cascade deletes (checkins,
/// freezes) work.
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
    DailyNotes,
    Tombstones,
  ],
  daos: [HabitsDao, ChatNotesDao, DailyNotesDao],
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
  int get schemaVersion => kSchemaVersion;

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
      if (from < 12) {
        await _migrateToV12(m);
      }
      if (from < 13) {
        await _migrateToV13(m);
      }
      if (from < 14) {
        await _migrateToV14(m);
      }
      if (from < 15) {
        await _migrateToV15(m);
      }
      if (from < 16) {
        await _migrateToV16(m);
      }
      if (from < 17) {
        await _migrateToV17(m);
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

  /// Schema v10: check-in completion timestamps + mood, and explicit
  /// skip-days. Existence guards keep upgrades from hand-built partial
  /// test schemas safe (same pattern as the v6–v8 steps).
  Future<void> _migrateToV10(Migrator m) async {
    if (await _tableExists('habit_checkins')) {
      if (!await _columnExists('habit_checkins', 'completed_at')) {
        await m.addColumn(habitCheckins, habitCheckins.completedAt);
      }
      if (!await _columnExists('habit_checkins', 'mood')) {
        await m.addColumn(habitCheckins, habitCheckins.mood);
      }
    }
    if (!await _tableExists('habit_skips')) {
      await m.createTable(habitSkips);
    }
  }

  /// Schema v11: interval/monthly schedule fields, end date, goal mode.
  /// Guarded like the v10 step.
  Future<void> _migrateToV11(Migrator m) async {
    if (!await _tableExists('habits')) return;
    if (!await _columnExists('habits', 'interval_days')) {
      await m.addColumn(habits, habits.intervalDays);
    }
    if (!await _columnExists('habits', 'month_day')) {
      await m.addColumn(habits, habits.monthDay);
    }
    if (!await _columnExists('habits', 'end_date')) {
      await m.addColumn(habits, habits.endDate);
    }
    if (!await _columnExists('habits', 'goal_mode')) {
      await m.addColumn(habits, habits.goalMode);
    }
  }

  /// Schema v12: habit stacking. Guarded like the v10/v11 steps.
  Future<void> _migrateToV12(Migrator m) async {
    if (!await _tableExists('habits')) return;
    if (!await _columnExists('habits', 'stacked_after_uuid')) {
      await m.addColumn(habits, habits.stackedAfterUuid);
    }
  }

  /// Schema v13: opt-in health auto check-in source. Guarded like v10–v12.
  Future<void> _migrateToV13(Migrator m) async {
    if (!await _tableExists('habits')) return;
    if (!await _columnExists('habits', 'health_metric')) {
      await m.addColumn(habits, habits.healthMetric);
    }
  }

  /// Schema v14: chat notes gain an optional parent for replies. The table
  /// guard keeps hand-built partial schemas safe, like the v10–v13 steps.
  Future<void> _migrateToV14(Migrator m) async {
    if (!await _tableExists('chat_notes')) {
      await m.createTable(chatNotes);
      return;
    }
    if (!await _columnExists('chat_notes', 'parent_uuid')) {
      await m.addColumn(chatNotes, chatNotes.parentUuid);
    }
  }

  /// Schema v15: chat notes gain voice-memo audio path + transcript. Guarded
  /// like the v10–v14 steps so hand-built partial schemas upgrade safely.
  Future<void> _migrateToV15(Migrator m) async {
    if (!await _tableExists('chat_notes')) return;
    if (!await _columnExists('chat_notes', 'audio_path')) {
      await m.addColumn(chatNotes, chatNotes.audioPath);
    }
    if (!await _columnExists('chat_notes', 'transcript')) {
      await m.addColumn(chatNotes, chatNotes.transcript);
    }
  }

  /// Schema v16: habits gain the timed goal flag. Guarded like the earlier
  /// steps so hand-built partial schemas upgrade safely.
  Future<void> _migrateToV16(Migrator m) async {
    if (!await _tableExists('habits')) return;
    if (!await _columnExists('habits', 'timed')) {
      await m.addColumn(habits, habits.timed);
    }
  }

  /// Schema v17: standalone daily mood and journal entries. Guarded like
  /// the earlier steps so hand-built partial schemas upgrade safely.
  Future<void> _migrateToV17(Migrator m) async {
    if (!await _tableExists('daily_notes')) {
      await m.createTable(dailyNotes);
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
