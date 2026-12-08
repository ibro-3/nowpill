import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/chat_repository.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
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
    expect(await HabitRepository(db).deleteWithUndo(999), isNull);
    expect(await ChatRepository(db).deleteWithUndo(999), isNull);
  });

  test('undo restores a habit with its skips (controller-carried)', () async {
    final habits = HabitRepository(db);
    final id = await habits.create(name: 'Stretch', color: 0xFF0088FF);
    await habits.skipHabitDay(id, '2026-12-03');
    await habits.skipHabitDay(id, '2026-12-05');
    final skipUuids = (await habits.getSkips(id)).map((s) => s.uuid).toList();
    expect(skipUuids, hasLength(2));

    final snapshot = await habits.deleteWithUndo(id);
    expect(snapshot, isA<HabitUndoSnapshot>());
    expect(await habits.getById(id), isNull);
    expect(await habits.getSkips(id), isEmpty);
    for (final uuid in skipUuids) {
      expect(await tombstoneExists(uuid), isTrue);
    }

    await restoreDeleted(db, snapshot!);
    final restoredSkips = await habits.getSkips(id);
    expect(restoredSkips.map((s) => s.date), ['2026-12-03', '2026-12-05']);
    for (final uuid in skipUuids) {
      expect(await tombstoneExists(uuid), isFalse);
    }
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
