import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/data/repositories/chat_repository.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/vacation.dart' as domain;

import 'test_database.dart';

/// Backup round-trip and corrupt-input hardening.
///
/// The JSON envelope is the user's only copy when a device dies: a restore
/// must reproduce every table byte-for-byte, a re-import must be idempotent,
/// and a corrupt file must fail cleanly without touching the database.
void main() {
  late AppDatabase db;
  late ExportService service;

  setUp(() {
    db = createTestDatabase();
    service = ExportService(db);
  });

  tearDown(() async {
    await db.close();
  });

  /// Seeds at least one row in every exported table, using the repositories
  /// (the same path the app writes through).
  Future<void> seedEverything() async {
    final habits = HabitRepository(db);
    final routineId = await habits.createRoutine('Morning', 0xFF111111);
    final habitId = await habits.create(
      name: 'Read',
      color: 0xFF5B8DEF,
      notes: 'twenty pages',
      iconKey: 'book',
      scheduleType: HabitScheduleType.weekdays,
      weekdays: [1, 3, 5],
      reminderTime: DateTime.utc(2026, 11, 20, 7, 30),
      freezeMode: FreezeMode.manual,
      targetAmount: 20,
      createdAt: DateTime.utc(2026, 10, 1),
      intervalDays: 2,
      monthDay: 5,
      endDate: '2026-12-31',
      goalMode: GoalMode.atMost,
      stackedAfterUuid: 'other-habit-uuid',
      healthMetric: HealthMetric.steps,
    );
    await habits.setHabitRoutine(habitId, routineId);
    await habits.checkIn(
      habitId,
      '2026-11-20',
      amount: 12,
      completedAt: DateTime.utc(2026, 11, 20, 8),
      mood: 4,
    );
    await habits.checkIn(habitId, '2026-11-21');
    await habits.placeFreeze(habitId, '2026-11-16');
    await habits.skipDay(habitId, '2026-11-19');

    // A valid timed goal: a numeric target, day-based schedule, at-least goal.
    await habits.create(
      name: 'Focus',
      color: 0xFF8B5CF6,
      targetAmount: 25,
      timed: true,
      createdAt: DateTime.utc(2026, 10, 3),
    );

    final quitId = await habits.create(
      name: 'Quit sugar',
      color: 0xFFEF4444,
      kind: HabitKind.quit,
      createdAt: DateTime.utc(2026, 10, 2),
    );
    await habits.logRelapse(quitId, '2026-11-18', note: 'cake');
    await habits.archive(quitId);

    await habits.createVacation('2026-12-20', '2026-12-27', allHabits: false);
    final vacation = (await habits.getAllVacationPeriods()).single;
    final habit = (await habits.getById(habitId))!;
    await habits.replaceVacationScopes(vacation.uuid, [
      domain.VacationScope(
        periodUuid: vacation.uuid,
        targetKind: VacationTargetKind.habit,
        targetUuid: habit.uuid,
      ),
    ]);

    await ChatRepository(db).create('a thought worth keeping');

    // A delete leaves a tombstone that must survive the backup too.
    await habits.removeCheckIn(habitId, '2026-11-21');
  }

  /// Sorted-key JSON of the envelope's `data`, so row order and the moving
  /// `exportedAt` never matter.
  String canonicalData(String json) {
    final decoded = jsonDecode(json) as Map<String, Object?>;
    return jsonEncode(_sorted(decoded['data']));
  }

  test('every table survives export → import → export unchanged', () async {
    await seedEverything();
    final firstJson = await service.exportToString();

    final fresh = createTestDatabase();
    addTearDown(fresh.close);
    await ExportService(fresh).importFromString(firstJson);
    final secondJson = await ExportService(fresh).exportToString();

    expect(canonicalData(secondJson), canonicalData(firstJson));

    // Spot-check the fields a user would notice losing.
    final habit = (await fresh.select(fresh.habits).get()).firstWhere(
      (h) => h.name == 'Read',
    );
    expect(habit.healthMetric, HealthMetric.steps);
    expect(habit.stackedAfterUuid, 'other-habit-uuid');
    expect(habit.goalMode, GoalMode.atMost);
    expect(habit.routineUuid, isNotNull);
    expect(habit.timed, isFalse);
    final focus = (await fresh.select(fresh.habits).get()).firstWhere(
      (h) => h.name == 'Focus',
    );
    expect(focus.timed, isTrue);
    expect(focus.targetAmount, 25);
    expect(await fresh.select(fresh.habitCheckins).get(), hasLength(1));
    expect(await fresh.select(fresh.habitFreezes).get(), hasLength(1));
    expect(await fresh.select(fresh.habitSkips).get(), hasLength(1));
    expect(await fresh.select(fresh.habitRelapses).get(), hasLength(1));
    expect(await fresh.select(fresh.vacationPeriods).get(), hasLength(1));
    expect(await fresh.select(fresh.vacationScopes).get(), hasLength(1));
    expect(await fresh.select(fresh.chatNotes).get(), hasLength(1));
    expect(await fresh.select(fresh.tombstones).get(), hasLength(1));
  });

  test(
    're-importing the same backup twice converges on identical data',
    () async {
      await seedEverything();
      final json = await service.exportToString();

      await service.importFromString(json);
      final once = canonicalData(await service.exportToString());
      await service.importFromString(json);
      final twice = canonicalData(await service.exportToString());

      expect(twice, once);
      expect(await db.select(db.habits).get(), hasLength(3));
      expect(await db.select(db.habitCheckins).get(), hasLength(1));
    },
  );

  test('a v15 payload imports with timed false', () async {
    final habits = HabitRepository(db);
    await habits.create(
      name: 'Focus',
      color: 0xFF8B5CF6,
      targetAmount: 25,
      timed: true,
    );
    final envelope =
        jsonDecode(await service.exportToString()) as Map<String, Object?>;
    envelope['schemaVersion'] = 15;
    final data = envelope['data']! as Map<String, Object?>;
    for (final row in data['habits']! as List<Object?>) {
      (row as Map<String, Object?>).remove('timed');
    }

    final fresh = createTestDatabase();
    addTearDown(fresh.close);
    await ExportService(fresh).importFromString(jsonEncode(envelope));

    final imported = await fresh.select(fresh.habits).get();
    expect(imported, hasLength(1));
    expect(
      imported.single.timed,
      isFalse,
      reason: 'v15 backups predate the timed goal flag',
    );
  });

  test('a merged v16 payload with null timed imports false', () async {
    // kSyncRowKeys normalizes a column an older peer never had to null, so a
    // merged v16 envelope can carry timed: null. It must import as false, not
    // fail the non-nullable column.
    final habits = HabitRepository(db);
    await habits.create(
      name: 'Focus',
      color: 0xFF8B5CF6,
      targetAmount: 25,
      timed: true,
    );
    final envelope =
        jsonDecode(await service.exportToString()) as Map<String, Object?>;
    final data = envelope['data']! as Map<String, Object?>;
    for (final row in data['habits']! as List<Object?>) {
      (row as Map<String, Object?>)['timed'] = null;
    }

    final fresh = createTestDatabase();
    addTearDown(fresh.close);
    await ExportService(fresh).importFromString(jsonEncode(envelope));

    final imported = await fresh.select(fresh.habits).get();
    expect(imported.single.timed, isFalse);
  });

  group('corrupt input is rejected without touching the database', () {
    /// A valid export of one habit + one check-in, so every corrupt variant
    /// starts from something the importer would otherwise accept.
    Future<String> seededExport() async {
      final habits = HabitRepository(db);
      final id = await habits.create(name: 'Keep me', color: 0xFF2DD4A8);
      await habits.checkIn(id, '2026-11-20');
      return service.exportToString();
    }

    Map<String, Object?> decoded(String json) =>
        jsonDecode(json) as Map<String, Object?>;

    Map<String, Object?> dataOf(Map<String, Object?> envelope) =>
        envelope['data']! as Map<String, Object?>;

    Future<void> expectRejected(String payload) async {
      final habitsBefore = await db.select(db.habits).get();
      final checkinsBefore = await db.select(db.habitCheckins).get();
      final tombstonesBefore = await db.select(db.tombstones).get();

      await expectLater(
        service.importFromString(payload),
        throwsA(isA<ImportFormatException>()),
      );

      expect(await db.select(db.habits).get(), habitsBefore);
      expect(await db.select(db.habitCheckins).get(), checkinsBefore);
      expect(await db.select(db.tombstones).get(), tombstonesBefore);
    }

    test('truncated JSON', () async {
      final json = await seededExport();
      await expectRejected(json.substring(0, json.length ~/ 2));
    });

    test('unknown future schema version', () async {
      final envelope = decoded(await seededExport());
      envelope['schemaVersion'] = kExportSchemaVersion + 1;
      await expectRejected(jsonEncode(envelope));
    });

    test('schema version below the minimum', () async {
      final envelope = decoded(await seededExport());
      envelope['schemaVersion'] = kMinImportSchemaVersion - 1;
      await expectRejected(jsonEncode(envelope));
    });

    test('wrong field type in a habit field', () async {
      final envelope = decoded(await seededExport());
      final habit = (dataOf(envelope)['habits']! as List).single;
      (habit as Map<String, Object?>)['color'] = 'not-a-color';
      await expectRejected(jsonEncode(envelope));
    });

    test('wrong field type in a child field', () async {
      final envelope = decoded(await seededExport());
      final checkin = (dataOf(envelope)['checkins']! as List).single;
      (checkin as Map<String, Object?>)['date'] = 42;
      await expectRejected(jsonEncode(envelope));
    });

    test('wrong field type in a routine field', () async {
      final envelope = decoded(await seededExport());
      dataOf(envelope)['routines'] = [
        {
          'id': 1,
          'uuid': 'routine-1',
          'updatedAt': 1,
          'name': 'Morning',
          'color': 'not-a-color',
          'sortOrder': 0,
        },
      ];
      await expectRejected(jsonEncode(envelope));
    });

    test('row that is not an object', () async {
      final envelope = decoded(await seededExport());
      dataOf(envelope)['habits'] = ['not-a-row'];
      await expectRejected(jsonEncode(envelope));
    });

    test('data lists replaced by a map', () async {
      final envelope = decoded(await seededExport());
      dataOf(envelope)['habits'] = {'id': 1};
      await expectRejected(jsonEncode(envelope));
    });

    test('missing data object', () async {
      final envelope = decoded(await seededExport());
      envelope.remove('data');
      await expectRejected(jsonEncode(envelope));
    });

    test('top-level JSON is not an object', () async {
      await seededExport();
      await expectRejected('[1, 2, 3]');
    });

    test('a constraint violation mid-restore rolls back every write', () async {
      // Valid JSON: two habit rows share a uuid (the unique sync identity), so
      // the batch insert fails after the replace-all deletes have run. The
      // transaction must put the original database back exactly as it was.
      final envelope = decoded(await seededExport());
      final data = dataOf(envelope);
      final habit = Map<String, Object?>.from(
        (data['habits']! as List).single as Map<String, Object?>,
      )..['id'] = 999;
      (data['habits']! as List).add(habit);

      final habitsBefore = await db.select(db.habits).get();
      final checkinsBefore = await db.select(db.habitCheckins).get();

      await expectLater(
        service.importFromString(jsonEncode(envelope)),
        throwsA(anything),
      );

      expect(await db.select(db.habits).get(), habitsBefore);
      expect(await db.select(db.habitCheckins).get(), checkinsBefore);
    });
  });
}

Object? _sorted(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((k) => '$k').toList()..sort();
    return {for (final key in keys) key: _sorted(value[key])};
  }
  if (value is List) return value.map(_sorted).toList();
  return value;
}
