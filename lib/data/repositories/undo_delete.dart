import 'package:drift/drift.dart';

import '../db/app_database.dart';

/// A complete snapshot of a hard delete, captured before the delete runs so
/// an Undo action can restore the row *and* everything that cascaded with it.
///
/// Restoring clears the matching tombstones and stamps fresh `updatedAt`
/// values, so folder sync sees a live row newer than the delete rather than
/// immediately re-applying it on another device.
sealed class UndoSnapshot {
  const UndoSnapshot();

  /// Stable row identities whose tombstones must be cleared on restore.
  List<String> get uuids;
}

class TaskUndoSnapshot extends UndoSnapshot {
  const TaskUndoSnapshot({
    required this.task,
    required this.subtasks,
    required this.links,
  });

  final Task task;
  final List<Subtask> subtasks;
  final List<TaskTag> links;

  @override
  List<String> get uuids => [task.uuid, ...subtasks.map((s) => s.uuid)];
}

class HabitUndoSnapshot extends UndoSnapshot {
  const HabitUndoSnapshot({
    required this.habit,
    required this.checkins,
    required this.freezes,
    required this.relapses,
    required this.scopes,
  });

  final Habit habit;
  final List<HabitCheckin> checkins;
  final List<HabitFreeze> freezes;
  final List<HabitRelapse> relapses;
  final List<VacationScope> scopes;

  @override
  List<String> get uuids => [
    habit.uuid,
    ...checkins.map((c) => c.uuid),
    ...freezes.map((f) => f.uuid),
    ...relapses.map((r) => r.uuid),
    ...scopes.map((s) => s.uuid),
  ];
}

class NoteUndoSnapshot extends UndoSnapshot {
  const NoteUndoSnapshot(this.note);

  final ChatNote note;

  @override
  List<String> get uuids => [note.uuid];
}

/// Restores a snapshot in one transaction. Guarded callers should catch
/// failures: a failed undo must never crash the snackbar action.
Future<void> restoreDeleted(AppDatabase db, UndoSnapshot snapshot) async {
  final now = DateTime.now().toUtc();
  await db.transaction(() async {
    for (final uuid in snapshot.uuids) {
      await (db.delete(db.tombstones)..where((t) => t.uuid.equals(uuid))).go();
    }
    switch (snapshot) {
      case TaskUndoSnapshot(:final task, :final subtasks, :final links):
        await db
            .into(db.tasks)
            .insert(
              task.toCompanion(true).copyWith(updatedAt: Value(now)),
              mode: InsertMode.insertOrReplace,
            );
        for (final subtask in subtasks) {
          await db
              .into(db.subtasks)
              .insert(
                subtask.toCompanion(true).copyWith(updatedAt: Value(now)),
                mode: InsertMode.insertOrReplace,
              );
        }
        for (final link in links) {
          await db
              .into(db.taskTags)
              .insert(
                link.toCompanion(true).copyWith(updatedAt: Value(now)),
                mode: InsertMode.insertOrReplace,
              );
        }
      case HabitUndoSnapshot(
        :final habit,
        :final checkins,
        :final freezes,
        :final relapses,
        :final scopes,
      ):
        await db
            .into(db.habits)
            .insert(
              habit.toCompanion(true).copyWith(updatedAt: Value(now)),
              mode: InsertMode.insertOrReplace,
            );
        for (final checkin in checkins) {
          await db
              .into(db.habitCheckins)
              .insert(
                checkin.toCompanion(true).copyWith(updatedAt: Value(now)),
                mode: InsertMode.insertOrReplace,
              );
        }
        for (final freeze in freezes) {
          await db
              .into(db.habitFreezes)
              .insert(
                freeze.toCompanion(true).copyWith(updatedAt: Value(now)),
                mode: InsertMode.insertOrReplace,
              );
        }
        for (final relapse in relapses) {
          await db
              .into(db.habitRelapses)
              .insert(
                relapse.toCompanion(true).copyWith(updatedAt: Value(now)),
                mode: InsertMode.insertOrReplace,
              );
        }
        for (final scope in scopes) {
          await db
              .into(db.vacationScopes)
              .insert(
                scope.toCompanion(true).copyWith(updatedAt: Value(now)),
                mode: InsertMode.insertOrReplace,
              );
        }
      case NoteUndoSnapshot(:final note):
        await db
            .into(db.chatNotes)
            .insert(
              note.toCompanion(true).copyWith(updatedAt: Value(now)),
              mode: InsertMode.insertOrReplace,
            );
    }
  });
}
