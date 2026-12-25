import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/domain/enums.dart';

import 'test_database.dart';

/// One fixture per backup schema version v1–v17, imported through the real
/// [ExportService] into a fresh database.
///
/// Each fixture has the shape that version's export actually produced: rows
/// only carry the columns that existed at the time. The importer's upgrade
/// path (not the fixture) has to fill every later column, so a fixture that
/// silently included a v14 key would hide a broken upgrade.
void main() {
  const habitUuid = 'habit-uuid';
  const checkinUuid = 'checkin-uuid';
  const freezeUuid = 'freeze-uuid';
  const deletedRowUuid = 'deleted-row-uuid';
  const deviceId = 'matrix-device';
  const checkinDate = '2026-11-20';
  const habitCreatedAt = 1000;
  const habitUpdatedAt = 2000;
  const checkinUpdatedAt = 3000;
  const freezeCreatedAt = 1500;
  const freezeUpdatedAt = 3500;

  Map<String, Object?> fixtureFor(int version) {
    final habit = <String, Object?>{
      'id': 1,
      'name': 'Matrix habit',
      'notes': 'from v$version',
      'iconKey': 'spark',
      'color': 0xFF2DD4A8,
      'scheduleType': HabitScheduleType.daily.index,
      'weekdays': null,
      'targetPerWeek': null,
      'reminderTime': null,
      'createdAt': habitCreatedAt,
      'archivedAt': null,
      'sortOrder': 0,
    };
    final checkin = <String, Object?>{
      'id': 1,
      'habitId': 1,
      'date': checkinDate,
      'note': 'matrix',
    };
    final freeze = <String, Object?>{
      'id': 1,
      'habitId': 1,
      'date': '2026-11-16',
      'createdAt': freezeCreatedAt,
    };

    if (version >= 2) habit['freezeMode'] = FreezeMode.manual.index;
    if (version >= 3) {
      habit['uuid'] = habitUuid;
      habit['updatedAt'] = habitUpdatedAt;
      checkin['uuid'] = checkinUuid;
      checkin['habitUuid'] = habitUuid;
      checkin['updatedAt'] = checkinUpdatedAt;
      freeze['uuid'] = freezeUuid;
      freeze['habitUuid'] = habitUuid;
      freeze['updatedAt'] = freezeUpdatedAt;
    }
    if (version >= 4) {
      habit['targetAmount'] = 8.0;
      checkin['amount'] = 8.0;
    }
    if (version >= 6) habit['kind'] = HabitKind.quit.index;
    if (version >= 7) {
      habit['routineId'] = 1;
      habit['routineUuid'] = 'routine-uuid';
    }
    if (version >= 10) {
      checkin['completedAt'] = 4000;
      checkin['mood'] = 4;
    }
    if (version >= 11) {
      habit['intervalDays'] = 3;
      habit['monthDay'] = 12;
      habit['endDate'] = '2026-12-31';
      habit['goalMode'] = GoalMode.atMost.index;
    }
    if (version >= 12) habit['stackedAfterUuid'] = 'stacked-habit-uuid';
    if (version >= 13) habit['healthMetric'] = HealthMetric.steps.index;
    if (version >= 16) {
      // A timed goal is build-only, at-least and needs a target amount. The
      // invariant is UI-enforced only: import never normalizes a payload.
      habit['kind'] = HabitKind.build.index;
      habit['goalMode'] = GoalMode.atLeast.index;
      habit['timed'] = true;
    }

    final tombstones = <Map<String, Object?>>[
      if (version >= 3)
        {
          'uuid': deletedRowUuid,
          'sourceTable': 'habit_checkins',
          'deletedAt': 5000,
          'deviceId': deviceId,
        },
      // Pre-v9 exports can carry task tombstones; the task tables are gone, so
      // the importer must drop these instead of importing dead weight.
      if (version >= 3 && version <= 8)
        {
          'uuid': 'task-uuid',
          'sourceTable': 'tasks',
          'deletedAt': 5000,
          'deviceId': deviceId,
        },
    ];

    return {
      'schemaVersion': version,
      'exportedAt': DateTime.utc(2026, 11, 22).millisecondsSinceEpoch,
      if (version >= 3) 'deviceId': deviceId,
      'data': <String, Object?>{
        if (version <= 8) ...{
          'tasks': [
            {'id': 1, 'title': 'Legacy task'},
          ],
          'subtasks': <Object?>[],
          'taskLists': <Object?>[],
          'tags': <Object?>[],
          'taskTags': <Object?>[],
        },
        'habits': [habit],
        'checkins': [checkin],
        if (version >= 2) 'freezes': [freeze],
        if (version >= 3) 'tombstones': tombstones,
        if (version >= 6) ...{
          'relapses': [
            {
              'id': 1,
              'uuid': 'relapse-uuid',
              'updatedAt': 6000,
              'habitId': 1,
              'habitUuid': habitUuid,
              'date': '2026-11-18',
              'note': null,
            },
          ],
          'vacations': [
            {
              'id': 1,
              'uuid': 'vacation-uuid',
              'updatedAt': 7000,
              'startDate': '2026-11-20',
              'endDate': '2026-11-22',
              if (version >= 7) 'allHabits': false,
            },
          ],
        },
        if (version >= 7) ...{
          'routines': [
            {
              'id': 1,
              'uuid': 'routine-uuid',
              'updatedAt': 9000,
              'name': 'Matrix routine',
              'color': 1,
              'sortOrder': 0,
            },
          ],
          'vacationScopes': [
            {
              'id': 1,
              'uuid': 'scope-uuid',
              'updatedAt': 8000,
              'periodUuid': 'vacation-uuid',
              'targetKind': VacationTargetKind.routine.index,
              'targetUuid': 'routine-uuid',
            },
          ],
        },
        if (version >= 8)
          'chatNotes': [
            {
              'id': 1,
              'uuid': 'note-uuid',
              'updatedAt': 10000,
              'createdAt': 10000,
              'body': 'matrix note',
              if (version >= 14) 'parentUuid': 'parent-uuid',
              if (version >= 15) ...{
                'audioPath': '/tmp/voice/matrix.m4a',
                'transcript': 'matrix transcript',
              },
            },
          ],
        if (version >= 10)
          'skips': [
            {
              'id': 1,
              'uuid': 'skip-uuid',
              'updatedAt': 11000,
              'habitId': 1,
              'habitUuid': habitUuid,
              'date': '2026-11-19',
              'createdAt': 11000,
            },
          ],
        if (version >= 17)
          'dailyNotes': [
            {
              'id': 1,
              'uuid': 'daily-note-uuid',
              'updatedAt': 12000,
              'date': checkinDate,
              'mood': 4,
              'note': 'from v$version',
            },
          ],
      },
    };
  }

  for (var version = 1; version <= kExportSchemaVersion; version++) {
    test('v$version fixture imports with the expected rows and fields', () async {
      final db = createTestDatabase();
      addTearDown(db.close);

      final envelope = await ExportService(db)
          .importFromString(jsonEncode(fixtureFor(version)));
      expect(envelope.schemaVersion, kExportSchemaVersion);

      // --- habits ---------------------------------------------------------
      final habit = (await db.select(db.habits).get()).single;
      expect(habit.name, 'Matrix habit');
      expect(habit.notes, 'from v$version');
      expect(
        habit.uuid,
        version >= 3 ? habitUuid : isNotEmpty,
        reason: 'pre-v3 rows get fresh uuids',
      );
      expect(
        habit.updatedAt.millisecondsSinceEpoch,
        version >= 3 ? habitUpdatedAt : habitCreatedAt,
        reason: 'pre-v3 updatedAt is derived from createdAt',
      );
      expect(
        habit.freezeMode,
        version >= 2 ? FreezeMode.manual : FreezeMode.auto,
      );
      expect(habit.targetAmount, version >= 4 ? 8.0 : isNull);
      expect(
        habit.kind,
        version >= 6 && version < 16 ? HabitKind.quit : HabitKind.build,
        reason: 'the v16 fixture is a timed habit, which is build-only',
      );
      expect(habit.routineUuid, version >= 7 ? 'routine-uuid' : isNull);
      expect(habit.routineId, version >= 7 ? isNotNull : isNull);
      expect(
        habit.goalMode,
        version >= 11 && version < 16 ? GoalMode.atMost : GoalMode.atLeast,
      );
      expect(habit.intervalDays, version >= 11 ? 3 : isNull);
      expect(habit.monthDay, version >= 11 ? 12 : isNull);
      expect(habit.endDate, version >= 11 ? '2026-12-31' : isNull);
      expect(
        habit.stackedAfterUuid,
        version >= 12 ? 'stacked-habit-uuid' : isNull,
      );
      expect(habit.healthMetric, version >= 13 ? HealthMetric.steps : isNull);
      expect(
        habit.timed,
        version >= 16,
        reason: 'pre-v16 payloads import as non-timed habits',
      );

      // --- checkins -------------------------------------------------------
      final checkin = (await db.select(db.habitCheckins).get()).single;
      expect(checkin.date, checkinDate);
      expect(checkin.habitId, habit.id, reason: 'parent id resolves locally');
      expect(checkin.habitUuid, habit.uuid, reason: 'parent uuid resolves');
      expect(checkin.uuid, version >= 3 ? checkinUuid : isNotEmpty);
      expect(
        checkin.updatedAt.millisecondsSinceEpoch,
        version >= 3
            ? checkinUpdatedAt
            : DateTime.parse('${checkinDate}T12:00:00Z').millisecondsSinceEpoch,
        reason: 'pre-v3 check-ins derive updatedAt from the day at noon UTC',
      );
      expect(checkin.amount, version >= 4 ? 8.0 : isNull);
      expect(
        checkin.completedAt?.millisecondsSinceEpoch,
        version >= 10 ? 4000 : isNull,
      );
      expect(checkin.mood, version >= 10 ? 4 : isNull);

      // --- freezes --------------------------------------------------------
      final freezes = await db.select(db.habitFreezes).get();
      expect(freezes, version >= 2 ? hasLength(1) : isEmpty);
      if (freezes.isNotEmpty) {
        final freeze = freezes.single;
        expect(freeze.date, '2026-11-16');
        expect(freeze.habitId, habit.id);
        expect(freeze.habitUuid, habit.uuid);
        expect(freeze.uuid, version >= 3 ? freezeUuid : isNotEmpty);
        expect(
          freeze.updatedAt.millisecondsSinceEpoch,
          version >= 3 ? freezeUpdatedAt : freezeCreatedAt,
        );
      }

      // --- daily notes -----------------------------------------------------
      final dailyNotes = await db.select(db.dailyNotes).get();
      expect(dailyNotes, version >= 17 ? hasLength(1) : isEmpty);
      if (dailyNotes.isNotEmpty) {
        expect(dailyNotes.single.date, checkinDate);
        expect(dailyNotes.single.mood, 4);
        expect(dailyNotes.single.note, 'from v$version');
      }

      // --- tombstones (task tombstones filtered) ---------------------------
      final tombstones = await db.select(db.tombstones).get();
      expect(tombstones, version >= 3 ? hasLength(1) : isEmpty);
      if (tombstones.isNotEmpty) {
        expect(tombstones.single.uuid, deletedRowUuid);
        expect(tombstones.single.sourceTable, 'habit_checkins');
        expect(tombstones.single.deviceId, deviceId);
      }

      // --- version-gated tables ------------------------------------------
      expect(
        await db.select(db.habitRelapses).get(),
        version >= 6 ? hasLength(1) : isEmpty,
      );
      final vacations = await db.select(db.vacationPeriods).get();
      expect(vacations, version >= 6 ? hasLength(1) : isEmpty);
      if (vacations.isNotEmpty) {
        // v6 vacations mean "pause everything"; v7+ carries the explicit flag.
        expect(vacations.single.allHabits, version >= 7 ? isFalse : isTrue);
      }
      expect(
        await db.select(db.routines).get(),
        version >= 7 ? hasLength(1) : isEmpty,
      );
      expect(
        await db.select(db.vacationScopes).get(),
        version >= 7 ? hasLength(1) : isEmpty,
      );
      final chatNotes = await db.select(db.chatNotes).get();
      expect(chatNotes, version >= 8 ? hasLength(1) : isEmpty);
      if (chatNotes.isNotEmpty) {
        expect(
          chatNotes.single.parentUuid,
          version >= 14 ? 'parent-uuid' : isNull,
        );
        expect(
          chatNotes.single.audioPath,
          version >= 15 ? '/tmp/voice/matrix.m4a' : isNull,
        );
        expect(
          chatNotes.single.transcript,
          version >= 15 ? 'matrix transcript' : isNull,
        );
      }
      expect(
        await db.select(db.habitSkips).get(),
        version >= 10 ? hasLength(1) : isEmpty,
      );
    });
  }
}
