import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/domain/enums.dart';

import 'test_database.dart';

void main() {
  late AppDatabase db;
  late HabitRepository repo;

  setUp(() {
    db = createTestDatabase();
    repo = HabitRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  group('HabitRepository CRUD', () {
    test('duplicating a quit habit starts a fresh clean streak', () async {
      final id = await repo.create(
        name: 'Quit',
        color: 0xFF2DD4A8,
        kind: HabitKind.quit,
        createdAt: DateTime(2025, 1, 1),
      );
      await repo.logRelapse(id, '2025-06-01');
      final source = (await repo.getById(id))!;

      final copyId = await repo.duplicate(source, name: 'Quit (copy)');
      final copy = (await repo.getById(copyId))!;

      expect(copy.kind, HabitKind.quit);
      expect(await repo.getRelapses(copyId), isEmpty);
      // A quit habit's createdAt is its quit date: the copy starts today,
      // not with the original's unearned clean streak.
      expect(
        copy.createdAt.difference(DateTime.now()).abs(),
        lessThan(const Duration(minutes: 2)),
      );
    });

    test('duplicate copies configuration and starts with no history', () async {
      final routineId = await repo.createRoutine('Morning', 0xFF2DD4A8);
      final id = await repo.create(
        name: 'Read',
        color: 0xFF2DD4A8,
        notes: '20 pages',
        scheduleType: HabitScheduleType.weeklyTarget,
        targetPerWeek: 3,
        reminderTime: DateTime.utc(2026, 1, 1, 9),
        targetAmount: 20,
        freezeMode: FreezeMode.manual,
      );
      final source = (await repo.getById(id))!
          .copyWith(routineId: Value(routineId));
      await repo.update(source);
      await repo.checkIn(id, '2026-01-01');

      final copyId = await repo.duplicate(source, name: 'Read (copy)');
      final copy = (await repo.getById(copyId))!;

      expect(copy.name, 'Read (copy)');
      expect(copy.color, source.color);
      expect(copy.notes, source.notes);
      expect(copy.scheduleType, source.scheduleType);
      expect(copy.targetPerWeek, source.targetPerWeek);
      expect(copy.reminderTime, source.reminderTime);
      expect(copy.targetAmount, source.targetAmount);
      expect(copy.freezeMode, source.freezeMode);
      expect(copy.routineId, routineId);
      expect(copy.sortOrder, greaterThan(source.sortOrder));
      expect(await repo.getCheckins(copyId), isEmpty);
    });

    test('create and read a daily habit', () async {
      final id = await repo.create(
        name: 'Meditate',
        color: 0xFF2DD4A8,
        notes: '10 minutes',
      );
      final habit = await repo.getById(id);
      expect(habit, isNotNull);
      expect(habit!.name, 'Meditate');
      expect(habit.scheduleType, HabitScheduleType.daily);
      expect(habit.archivedAt, isNull);
      expect(habit.timed, isFalse);
    });

    test('a timed goal survives create and duplicate', () async {
      final id = await repo.create(
        name: 'Focus',
        color: 0xFF2DD4A8,
        targetAmount: 25,
        timed: true,
      );
      final source = (await repo.getById(id))!;
      expect(source.timed, isTrue);

      final copyId = await repo.duplicate(source, name: 'Focus (copy)');
      expect((await repo.getById(copyId))!.timed, isTrue);
    });

    test('create a weekdays habit stores the weekday list', () async {
      final id = await repo.create(
        name: 'Gym',
        color: 0xFFFF6B5E,
        scheduleType: HabitScheduleType.weekdays,
        weekdays: [1, 3, 5],
      );
      final habit = await repo.getById(id);
      expect(habit!.weekdays, [1, 3, 5]);
    });

    test('create a weekly-target habit', () async {
      final id = await repo.create(
        name: 'Read',
        color: 0xFFFFB454,
        scheduleType: HabitScheduleType.weeklyTarget,
        targetPerWeek: 3,
      );
      final habit = await repo.getById(id);
      expect(habit!.targetPerWeek, 3);
    });

    test('reorder persists sortOrder', () async {
      final a = await repo.create(name: 'A', color: 0xFF2DD4A8, sortOrder: 0);
      final b = await repo.create(name: 'B', color: 0xFFFF6B5E, sortOrder: 1);
      await repo.reorder([b, a]);
      expect((await repo.getById(b))!.sortOrder, 0);
      expect((await repo.getById(a))!.sortOrder, 1);
    });

    test('archive hides from active but keeps history', () async {
      final id = await repo.create(name: 'Archive me', color: 0xFF000000);
      await repo.checkIn(id, '2026-11-22');
      await repo.archive(id, at: DateTime.utc(2026, 11, 22));

      final active = await repo.watchActive().first;
      expect(active, isEmpty);

      final all = await repo.watchAll().first;
      expect(all.length, 1);
      expect(all.single.archivedAt, isNotNull);

      final checkins = await repo.getCheckins(id);
      expect(checkins.length, 1);
    });

    test('unarchive restores to active', () async {
      final id = await repo.create(name: 'Restore me', color: 0xFF000000);
      await repo.archive(id);
      await repo.unarchive(id);
      final active = await repo.watchActive().first;
      expect(active.length, 1);
    });

    test('hard delete cascades to checkins', () async {
      final id = await repo.create(name: 'Delete me', color: 0xFF000000);
      await repo.checkIn(id, '2026-11-22');
      await repo.delete(id);
      final checkins = await db.select(db.habitCheckins).get();
      expect(checkins, isEmpty);
    });
  });

  group('check-ins', () {
    test('check-in is idempotent per habit+date', () async {
      final id = await repo.create(name: 'Once a day', color: 0xFF000000);
      final first = await repo.checkIn(id, '2026-11-22');
      final second = await repo.checkIn(id, '2026-11-22');
      expect(first, greaterThan(0));
      expect(second, -1);
      final checkins = await repo.getCheckins(id);
      expect(checkins.length, 1);
    });

    test('different dates create separate checkins', () async {
      final id = await repo.create(name: 'Daily', color: 0xFF000000);
      await repo.checkIn(id, '2026-11-21');
      await repo.checkIn(id, '2026-11-22');
      final checkins = await repo.getCheckins(id);
      expect(checkins.length, 2);
      expect(checkins.map((c) => c.date), ['2026-11-21', '2026-11-22']);
    });

    test('removeCheckIn deletes a specific day', () async {
      final id = await repo.create(name: 'Backfill', color: 0xFF000000);
      await repo.checkIn(id, '2026-11-21');
      await repo.checkIn(id, '2026-11-22');
      final removed = await repo.removeCheckIn(id, '2026-11-21');
      expect(removed, 1);
      final checkins = await repo.getCheckins(id);
      expect(checkins.single.date, '2026-11-22');
    });

    test('getCheckinsInRange filters inclusively', () async {
      final id = await repo.create(name: 'Range', color: 0xFF000000);
      await repo.checkIn(id, '2026-11-20');
      await repo.checkIn(id, '2026-11-21');
      await repo.checkIn(id, '2026-11-22');
      await repo.checkIn(id, '2026-11-23');
      final range = await repo.getCheckinsInRange(
        id,
        '2026-11-21',
        '2026-11-22',
      );
      expect(range.map((c) => c.date), ['2026-11-21', '2026-11-22']);
    });

    test('checkins stream emits on insert', () async {
      final id = await repo.create(name: 'Streamed', color: 0xFF000000);
      final emissions = <List<HabitCheckin>>[];
      final sub = repo.watchCheckins(id).listen(emissions.add);
      await pumpEventQueue();

      await repo.checkIn(id, '2026-11-22');
      await pumpEventQueue();
      expect(emissions.last.length, 1);

      await sub.cancel();
    });
  });
}
