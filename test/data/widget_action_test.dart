import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/widget/widget_action_handler.dart';
import 'package:nowpill/domain/date_utils.dart';

import 'test_database.dart';

/// Widget check-in action path: payload parsing and the repository apply
/// (sync-stamped, measurable goals completed, fresh snapshot returned).
void main() {
  group('parseWidgetActionPayload', () {
    test('valid check payload', () {
      final p = parseWidgetActionPayload('check:42');
      expect(p, isNotNull);
      expect(p!.action, kWidgetActionCheck);
      expect(p.habitId, 42);
    });

    test('malformed payloads are rejected', () {
      for (final s in [
        null,
        '',
        'check',
        'check:',
        'check:abc',
        'open',
        'check:1:2',
        'done:1',
      ]) {
        expect(parseWidgetActionPayload(s), isNull, reason: '$s');
      }
    });

    test('parses checkName and splits on the first colon', () {
      final p = parseWidgetActionPayload('checkName:Read: deep work');
      expect(p, isNotNull);
      expect(p!.action, kWidgetActionCheck);
      expect(p.habitId, isNull);
      expect(p.habitName, 'Read: deep work');
    });

    test('trims whitespace and rejects empty names', () {
      expect(parseWidgetActionPayload('checkName:  Read  ')?.habitName, 'Read');
      expect(parseWidgetActionPayload('checkName:'), isNull);
      expect(parseWidgetActionPayload('checkName:   '), isNull);
    });
  });

  group('applyWidgetCheckIn', () {
    late AppDatabase db;
    late HabitRepository habits;

    setUp(() {
      db = createTestDatabase();
      habits = HabitRepository(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('checks in today and returns a fresh snapshot', () async {
      final id = await habits.create(name: 'Read', color: 0xFF2DD4A8);
      final snapshot = await applyWidgetCheckIn(db, id);
      expect(snapshot, isNotNull);
      final checkins = await habits.getCheckins(id);
      expect(checkins.single.date, formatDate(DateTime.now()));
      expect(snapshot!.done, 1);
      expect(snapshot.total, 1);
      expect(snapshot.habits.single.done, isTrue);
      expect(snapshot.nextUndoneHabit, isNull);
    });

    test('measurable habit completes the whole goal', () async {
      final id = await habits.create(
        name: 'Water',
        color: 0xFF5B8DEF,
        targetAmount: 8,
      );
      await habits.checkIn(id, formatDate(DateTime.now()), amount: 3);
      final snapshot = await applyWidgetCheckIn(db, id);
      final checkins = await habits.getCheckins(id);
      expect(checkins.single.amount, 8);
      expect(snapshot!.habits.single.done, isTrue);
    });

    test('classic check-in is idempotent', () async {
      final id = await habits.create(name: 'Read', color: 0xFF2DD4A8);
      await applyWidgetCheckIn(db, id);
      await applyWidgetCheckIn(db, id);
      expect(await habits.getCheckins(id), hasLength(1));
    });

    test('missing or archived habit is a guarded no-op', () async {
      expect(await applyWidgetCheckIn(db, 999), isNull);
      final id = await habits.create(name: 'Read', color: 0xFF2DD4A8);
      await habits.archive(id);
      expect(await applyWidgetCheckIn(db, id), isNull);
      expect(await habits.getCheckins(id), isEmpty);
    });

    test('updatedAt is stamped so sync picks the write up', () async {
      final id = await habits.create(name: 'Read', color: 0xFF2DD4A8);
      final before = DateTime.now().toUtc().millisecondsSinceEpoch;
      await applyWidgetCheckIn(db, id);
      final checkins = await habits.getCheckins(id);
      expect(
        checkins.single.updatedAt.millisecondsSinceEpoch,
        greaterThanOrEqualTo(before - 1000),
      );
    });
  });

  group('applyWidgetCheckInByName', () {
    late AppDatabase db;
    late HabitRepository habits;

    setUp(() {
      db = createTestDatabase();
      habits = HabitRepository(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('checks in the unique case-insensitive match', () async {
      final id = await habits.create(name: 'Read', color: 0xFF2DD4A8);
      final snapshot = await applyWidgetCheckInByName(db, 'read');
      expect(snapshot, isNotNull);
      final checkins = await habits.getCheckins(id);
      expect(checkins.single.date, formatDate(DateTime.now()));
      expect(snapshot!.done, 1);
    });

    test('ignores archived habits and unknown names', () async {
      final id = await habits.create(name: 'Read', color: 0xFF2DD4A8);
      await habits.archive(id);
      expect(await applyWidgetCheckInByName(db, 'Read'), isNull);
      expect(await applyWidgetCheckInByName(db, 'Nope'), isNull);
      expect(await habits.getCheckins(id), isEmpty);
    });

    test('ambiguous names resolve by sortOrder then id', () async {
      // Both active and named 'Read'; the second has the lower sortOrder,
      // so it must win the tie-break.
      final first = await habits.create(
        name: 'Read',
        color: 0xFF2DD4A8,
        sortOrder: 5,
      );
      final second = await habits.create(
        name: 'Read',
        color: 0xFF5B8DEF,
        sortOrder: 1,
      );
      await applyWidgetCheckInByName(db, 'Read');
      expect(await habits.getCheckins(second), hasLength(1));
      expect(await habits.getCheckins(first), isEmpty);
    });

    test('equal sortOrder resolves by lowest id', () async {
      // Same name AND same sortOrder: the lower id must win.
      final first = await habits.create(
        name: 'Read',
        color: 0xFF2DD4A8,
        sortOrder: 3,
      );
      final second = await habits.create(
        name: 'Read',
        color: 0xFF5B8DEF,
        sortOrder: 3,
      );
      expect(second, greaterThan(first), reason: 'ids increase with creation');
      await applyWidgetCheckInByName(db, 'Read');
      expect(await habits.getCheckins(first), hasLength(1));
      expect(await habits.getCheckins(second), isEmpty);
    });

    test('re-applying by name is idempotent', () async {
      final id = await habits.create(name: 'Read', color: 0xFF2DD4A8);
      await applyWidgetCheckInByName(db, 'Read');
      await applyWidgetCheckInByName(db, 'Read');
      expect(await habits.getCheckins(id), hasLength(1));
    });
  });
}
