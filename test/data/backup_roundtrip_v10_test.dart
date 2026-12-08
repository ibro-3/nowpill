import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';

import 'test_database.dart';

/// Export schema v10 round-trip: interval/monthly fields, stacking links,
/// routine time blocks, and explicit skips survive a backup restore; a v9
/// payload (no v10 keys) imports with null/0 defaults and no skips.
void main() {
  late AppDatabase db;
  late HabitRepository habits;

  setUp(() {
    db = createTestDatabase();
    habits = HabitRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  /// Seeds a parent habit, a stacked/interval habit with skips, and a
  /// time-blocked routine. Returns the stacked habit's id.
  Future<int> seedV10() async {
    final morningId = await habits.createRoutine('Morning', 0xFF2DD4A8);
    final morning = (await habits.getAllRoutines()).singleWhere(
      (r) => r.id == morningId,
    );
    await habits.updateRoutine(
      morning.copyWith(
        startMinute: const Value(420),
        endMinute: const Value(540),
      ),
    );

    await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    final waterId = await habits.create(
      name: 'Water',
      color: 0xFF5B8DEF,
      intervalDays: 3,
      targetPerMonth: 10,
      stackAfterHabitId: 1,
      stackDelayMinutes: 15,
    );
    await habits.checkIn(waterId, '2026-12-01');
    await habits.skipHabitDay(waterId, '2026-12-02');
    await habits.skipHabitDay(waterId, '2026-12-05');
    return waterId;
  }

  group('v10 backup round-trip', () {
    test('preserves new habit/routine fields and skips', () async {
      final waterId = await seedV10();
      final service = ExportService(db);
      final json = await service.exportToString();
      final decoded = jsonDecode(json) as Map<String, Object?>;
      expect(decoded['schemaVersion'], 10);
      final data = decoded['data'] as Map<String, Object?>;
      expect(data['skips'], hasLength(2));

      final fresh = createTestDatabase();
      addTearDown(fresh.close);
      await ExportService(fresh).importFromString(json);

      final freshHabits = HabitRepository(fresh);
      final water = (await freshHabits.getAll()).firstWhere(
        (h) => h.id == waterId,
      );
      expect(water.intervalDays, 3);
      expect(water.targetPerMonth, 10);
      expect(water.stackAfterHabitId, 1);
      final freshMeditate = (await freshHabits.getAll()).firstWhere(
        (h) => h.name == 'Meditate',
      );
      expect(water.stackAfterHabitUuid, freshMeditate.uuid);
      expect(water.stackDelayMinutes, 15);

      final routine = (await freshHabits.getAllRoutines()).single;
      expect(routine.startMinute, 420);
      expect(routine.endMinute, 540);

      final skips = await freshHabits.watchSkips(water.id).first;
      expect(skips.map((s) => s.date), ['2026-12-02', '2026-12-05']);
      expect(skips.every((s) => s.habitUuid == water.uuid), isTrue);
      expect(await fresh.select(fresh.habitCheckins).get(), hasLength(1));
    });

    test('v9 payload imports with null/0 defaults and no skips', () async {
      await seedV10();
      final decoded = jsonDecode(
        await ExportService(db).exportToString(),
      ) as Map<String, Object?>;
      decoded['schemaVersion'] = 9;
      final data = decoded['data'] as Map<String, Object?>;
      data.remove('skips');
      for (final h in data['habits'] as List) {
        final row = h as Map<String, dynamic>;
        row.remove('intervalDays');
        row.remove('targetPerMonth');
        row.remove('stackAfterHabitId');
        row.remove('stackAfterHabitUuid');
        row.remove('stackDelayMinutes');
      }
      for (final r in data['routines'] as List) {
        final row = r as Map<String, dynamic>;
        row.remove('startMinute');
        row.remove('endMinute');
      }

      final fresh = createTestDatabase();
      addTearDown(fresh.close);
      final envelope = await ExportService(fresh)
          .importFromString(jsonEncode(decoded));

      expect(envelope.schemaVersion, 10);
      expect(envelope.skips, isEmpty);
      final freshHabits = HabitRepository(fresh);
      final water = (await freshHabits.getAll()).singleWhere(
        (h) => h.name == 'Water',
      );
      expect(water.intervalDays, isNull);
      expect(water.targetPerMonth, isNull);
      expect(water.stackAfterHabitId, isNull);
      expect(water.stackAfterHabitUuid, isNull);
      expect(water.stackDelayMinutes, 0);

      final routine = (await freshHabits.getAllRoutines()).single;
      expect(routine.startMinute, isNull);
      expect(routine.endMinute, isNull);
      expect(await freshHabits.watchSkips(water.id).first, isEmpty);
    });
  });

  group('stackDelayMinutes normalization', () {
    test('explicit null in a v10 payload decodes as 0', () async {
      await seedV10();
      final decoded = jsonDecode(
        await ExportService(db).exportToString(),
      ) as Map<String, Object?>;
      expect(decoded['schemaVersion'], 10);
      final data = decoded['data'] as Map<String, Object?>;
      for (final h in data['habits'] as List) {
        (h as Map<String, dynamic>)['stackDelayMinutes'] = null;
      }

      final envelope = ExportService(db).parseEnvelope(jsonEncode(decoded));
      expect(envelope.habits, isNotEmpty);
      expect(envelope.habits.every((h) => h.stackDelayMinutes == 0), isTrue);
    });
  });

  group('skips repository', () {
    test('skipHabitDay is idempotent; unskipHabitDay removes', () async {
      final id = await habits.create(name: 'Read', color: 0xFF2DD4A8);
      await habits.skipHabitDay(id, '2026-12-03');
      await habits.skipHabitDay(id, '2026-12-03');
      var skips = await habits.watchSkips(id).first;
      expect(skips, hasLength(1));
      expect(skips.single.date, '2026-12-03');
      expect(await habits.watchAllSkips().first, hasLength(1));

      await habits.unskipHabitDay(id, '2026-12-03');
      skips = await habits.watchSkips(id).first;
      expect(skips, isEmpty);

      // Unskipping a non-skipped day is a harmless no-op.
      await habits.unskipHabitDay(id, '2026-12-03');
      expect(await habits.watchSkips(id).first, isEmpty);
    });

    test('create() defaults new fields to null/0', () async {
      final id = await habits.create(name: 'Plain', color: 1);
      final habit = (await habits.getAll()).singleWhere((h) => h.id == id);
      expect(habit.intervalDays, isNull);
      expect(habit.targetPerMonth, isNull);
      expect(habit.stackAfterHabitId, isNull);
      expect(habit.stackDelayMinutes, 0);
    });
  });
}
