import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables.dart';

part 'daily_notes_dao.g.dart';

/// Data access for standalone daily mood and journal entries.
@DriftAccessor(tables: [DailyNotes, Tombstones])
class DailyNotesDao extends DatabaseAccessor<AppDatabase>
    with _$DailyNotesDaoMixin {
  DailyNotesDao(super.db);

  /// Newest day first.
  Stream<List<DailyNote>> watchAll() {
    return (select(
      dailyNotes,
    )..orderBy([(n) => OrderingTerm.desc(n.date)])).watch();
  }

  Future<DailyNote?> forDate(String date) {
    return (select(
      dailyNotes,
    )..where((n) => n.date.equals(date))).getSingleOrNull();
  }

  /// Inserts or replaces the entry for [date], preserving its sync uuid and
  /// stamping `updatedAt` so LWW sync sees the new content.
  ///
  /// Runs in a transaction: this Drift version has no `onConflictUpdate` for
  /// [DailyNotes], and two racing upserts for the same new date would both
  /// see no existing row and violate `UNIQUE(daily_notes.date)`. Drift
  /// serializes transactions on the same executor, so the read-then-write is
  /// atomic.
  Future<void> upsert({required String date, int? mood, String? note}) async {
    await attachedDatabase.transaction(() async {
      final now = DateTime.now().toUtc();
      final existing = await forDate(date);
      if (existing == null) {
        await into(dailyNotes).insert(
          DailyNotesCompanion(
            uuid: Value(syncUuid.v4()),
            updatedAt: Value(now),
            date: Value(date),
            mood: Value(mood),
            note: Value(note),
          ),
        );
        return;
      }
      await (super.update(
        dailyNotes,
      )..where((n) => n.id.equals(existing.id))).write(
        DailyNotesCompanion(
          updatedAt: Value(now),
          mood: Value(mood),
          note: Value(note),
        ),
      );
    });
  }

  /// Deletes the entry for [date] and records its uuid for sync.
  Future<void> deleteForDate(String date) async {
    await attachedDatabase.transaction(() async {
      final note = await forDate(date);
      if (note == null) return;
      await into(tombstones).insert(
        TombstonesCompanion.insert(
          uuid: note.uuid,
          sourceTable: 'dailyNotes',
          deletedAt: DateTime.now().toUtc(),
          deviceId: attachedDatabase.deviceId,
        ),
        mode: InsertMode.insertOrReplace,
      );
      await (super.delete(dailyNotes)..where((n) => n.id.equals(note.id))).go();
    });
  }
}
