import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/chat_repository.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/tag_repository.dart';
import 'package:nowpill/data/repositories/task_repository.dart';
import 'package:nowpill/data/repositories/undo_delete.dart';
import 'package:nowpill/domain/enums.dart';

import 'test_database.dart';

void main() {
  late AppDatabase db;
  setUp(() {
    db = createTestDatabase();
  });
  tearDown(() async {
    await db.close();
  });

  Future<bool> tombstoneExists(String uuid) async {
    final rows = await (db.select(
      db.tombstones,
    )..where((t) => t.uuid.equals(uuid))).get();
    return rows.isNotEmpty;
  }

  test('undo restores a task with its subtasks and tag links', () async {
    final tasks = TaskRepository(db);
    final tags = TagRepository(db);
    final id = await tasks.create(title: 'Undo me');
    final task = (await tasks.getById(id))!;
    await db.tasksDao.insertSubtask(
      SubtasksCompanion.insert(
        taskId: id,
        taskUuid: task.uuid,
        title: 'Step one',
      ),
    );
    final tagId = await tags.create(name: 'home', color: 0xFF00FF00);
    await db.tasksDao.setTaskTags(id, [tagId]);

    final snapshot = await tasks.deleteWithUndo(id);
    expect(snapshot, isA<TaskUndoSnapshot>());
    expect(await tasks.getById(id), isNull);
    expect(await tombstoneExists(task.uuid), isTrue);
    expect((await db.tasksDao.getSubtasks(id)).length, 0);

    await restoreDeleted(db, snapshot!);
    final restored = await tasks.getById(id);
    expect(restored?.title, 'Undo me');
    expect(restored?.id, id);
    expect((await db.tasksDao.getSubtasks(id)).single.title, 'Step one');
    expect((await db.tasksDao.getAllTaskTags()).length, 1);
    expect(await tombstoneExists(task.uuid), isFalse);
  });

  test('undo restores a habit with its check-ins', () async {
    final habits = HabitRepository(db);
    final id = await habits.create(name: 'Meditate', color: 0xFF0088FF);
    final habit = (await habits.getById(id))!;
    await habits.checkIn(id, '2026-11-28');

    final snapshot = await habits.deleteWithUndo(id);
    expect(snapshot, isA<HabitUndoSnapshot>());
    expect(await habits.getById(id), isNull);
    expect(await tombstoneExists(habit.uuid), isTrue);

    await restoreDeleted(db, snapshot!);
    final restored = await habits.getById(id);
    expect(restored?.name, 'Meditate');
    expect((await habits.getCheckins(id)).length, 1);
    expect(await tombstoneExists(habit.uuid), isFalse);
  });

  test('undo restores a chat note', () async {
    final chat = ChatRepository(db);
    final id = await chat.create('remember this');
    final note = (await chat.getAll()).single;

    final snapshot = await chat.deleteWithUndo(id);
    expect(snapshot, isA<NoteUndoSnapshot>());
    expect(await chat.getAll(), isEmpty);
    expect(await tombstoneExists(note.uuid), isTrue);

    await restoreDeleted(db, snapshot!);
    expect((await chat.getAll()).single.body, 'remember this');
    expect(await tombstoneExists(note.uuid), isFalse);
  });

  test('undo of a missing row is a no-op', () async {
    expect(await TaskRepository(db).deleteWithUndo(999), isNull);
    expect(await HabitRepository(db).deleteWithUndo(999), isNull);
    expect(await ChatRepository(db).deleteWithUndo(999), isNull);
  });

  test('quit habits keep their relapses through undo', () async {
    final habits = HabitRepository(db);
    final id = await habits.create(
      name: 'No smoking',
      color: 0xFFFF8800,
      kind: HabitKind.quit,
      createdAt: DateTime(2026, 11, 1),
    );
    await habits.logRelapse(id, '2026-11-20', note: 'lapse');
    final snapshot = await habits.deleteWithUndo(id);
    expect(snapshot, isA<HabitUndoSnapshot>());

    await restoreDeleted(db, snapshot!);
    expect((await habits.getRelapses(id)).single.note, 'lapse');
  });
}
