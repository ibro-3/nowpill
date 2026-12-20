import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' show Value;
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/widget/widget_bridge_service.dart';
import 'package:nowpill/data/widget/widget_snapshot.dart';
import 'package:nowpill/data/widget/widget_snapshot_controller.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/vacation.dart' as vacation;

import 'test_database.dart';

/// Records bridge pushes instead of touching a platform channel.
class RecordingBridge extends WidgetBridgeService {
  final List<WidgetSnapshot> pushed = [];

  @override
  bool get supported => true;

  @override
  Future<bool> update(WidgetSnapshot snapshot) async {
    pushed.add(snapshot);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v4 widget data (routines)', () {
    test('toJson pins the v4 keys for snapshot, habits and routines', () {
      const snap = WidgetSnapshot(
        done: 1,
        total: 2,
        remaining: 1,
        allDone: false,
        topStreak: 3,
        topHabitName: 'Read',
        dateKey: '2026-12-17',
        updatedAtMillis: 123,
        habits: [
          WidgetHabit(
            id: 7,
            name: 'Read',
            done: true,
            color: 0xFF2DD4A8,
            routineId: 4,
          ),
          WidgetHabit(id: 8, name: 'Walk', done: false, color: 0xFF5B8DEF),
        ],
        routines: [
          WidgetRoutine(
            id: 4,
            name: 'Morning',
            color: 0xFFFF6B5E,
            remaining: 1,
            total: 2,
          ),
        ],
      );
      final json = snap.toJson();
      final habits = json['habits'] as List;
      expect((habits[0] as Map)['routineId'], 4);
      expect((habits[1] as Map)['routineId'], isNull);
      final routines = json['routines'] as List;
      expect(routines, hasLength(1));
      expect(routines.single, {
        'id': 4,
        'name': 'Morning',
        'color': 0xFFFF6B5E,
        'remaining': 1,
        'total': 2,
      });
    });

    test('equality includes the timestamp so a fresh push is not skipped', () {
      const a = WidgetSnapshot(
        done: 0,
        total: 1,
        remaining: 1,
        allDone: false,
        topStreak: 0,
        topHabitName: '',
        dateKey: '2026-12-17',
        updatedAtMillis: 1,
      );
      const b = WidgetSnapshot(
        done: 0,
        total: 1,
        remaining: 1,
        allDone: false,
        topStreak: 0,
        topHabitName: '',
        dateKey: '2026-12-17',
        updatedAtMillis: 2,
      );
      expect(a == b, isFalse);
      expect(a.hashCode == b.hashCode, isFalse);
    });

    test('a timestamp-only change reaches the platform channel', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel('app.nowpill/widget');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final bridge = WidgetBridgeService();
      const a = WidgetSnapshot(
        done: 0,
        total: 1,
        remaining: 1,
        allDone: false,
        topStreak: 0,
        topHabitName: '',
        dateKey: '2026-12-17',
        updatedAtMillis: 1,
      );
      const b = WidgetSnapshot(
        done: 0,
        total: 1,
        remaining: 1,
        allDone: false,
        topStreak: 0,
        topHabitName: '',
        dateKey: '2026-12-17',
        updatedAtMillis: 2,
      );
      await bridge.update(a);
      await bridge.update(b);
      await bridge.update(b); // identical: skipped
      expect(calls, hasLength(2));
    });
  });

  group('WidgetSnapshotController v4', () {
    late AppDatabase db;
    late RecordingBridge bridge;
    late WidgetSnapshotController controller;
    final now = DateTime(2026, 12, 17, 8);

    setUp(() {
      db = createTestDatabase();
      bridge = RecordingBridge();
      controller = WidgetSnapshotController(
        habits: HabitRepository(db),
        bridge: bridge,
        clock: () => now,
      );
    });

    tearDown(() async {
      await controller.dispose();
      await db.close();
    });

    test(
      'routine rows carry remaining/total from due, undone habits',
      () async {
        final habits = HabitRepository(db);
        final routine = await habits.createRoutine('Morning', 0xFFFF6B5E);
        final read = await habits.create(name: 'Read', color: 0xFF2DD4A8);
        final walk = await habits.create(name: 'Walk', color: 0xFF5B8DEF);
        await habits.setHabitRoutine(read, routine);
        await habits.setHabitRoutine(walk, routine);
        await habits.checkIn(read, formatDate(now));

        await controller.refresh();

        final row = bridge.pushed.single.routines.single;
        expect(row.id, routine);
        expect(row.name, 'Morning');
        expect(row.total, 2);
        expect(row.remaining, 1);
      },
    );

    test('habit rows expose their routineId', () async {
      final habits = HabitRepository(db);
      final routine = await habits.createRoutine('Morning', 0xFFFF6B5E);
      final read = await habits.create(name: 'Read', color: 0xFF2DD4A8);
      await habits.setHabitRoutine(read, routine);

      await controller.refresh();

      expect(bridge.pushed.single.habits.single.routineId, routine);
    });

    test('paused habits are not counted in routine totals', () async {
      final habits = HabitRepository(db);
      final routineId = await habits.createRoutine('Morning', 0xFFFF6B5E);
      final read = await habits.create(name: 'Read', color: 0xFF2DD4A8);
      await habits.update(
        (await habits.getById(
          read,
        ))!.copyWith(createdAt: now.subtract(const Duration(days: 12)).toUtc()),
      );
      await habits.setHabitRoutine(read, routineId);
      final today = formatDate(now);
      await habits.createVacation(today, today, allHabits: false);
      final period = (await habits.getAllVacationPeriods()).single;
      final routine = (await habits.getAllRoutines()).single;
      await habits.replaceVacationScopes(period.uuid, [
        vacation.VacationScope(
          periodUuid: period.uuid,
          targetKind: VacationTargetKind.routine,
          targetUuid: routine.uuid,
        ),
      ]);

      await controller.refresh();

      final row = bridge.pushed.single.routines.single;
      expect(row.total, 0);
      expect(row.remaining, 0);
      expect(bridge.pushed.single.habits, isEmpty);
    });

    test('routines with nothing due today still appear as 0/0', () async {
      final habits = HabitRepository(db);
      await habits.createRoutine('Evening', 0xFF5B8DEF);

      await controller.refresh();

      final row = bridge.pushed.single.routines.single;
      expect(row.name, 'Evening');
      expect(row.total, 0);
      expect(row.remaining, 0);
    });

    test('routines are ordered by sortOrder', () async {
      final habits = HabitRepository(db);
      await habits.createRoutine('Second', 0xFF5B8DEF, sortOrder: 2);
      await habits.createRoutine('First', 0xFFFF6B5E, sortOrder: 1);

      await controller.refresh();

      expect(bridge.pushed.single.routines.map((r) => r.name).toList(), [
        'First',
        'Second',
      ]);
    });

    test('habits past their end date are not due', () async {
      final habits = HabitRepository(db);
      final id = await habits.create(name: 'Read', color: 0xFF2DD4A8);
      await habits.update(
        (await habits.getById(id))!.copyWith(
          createdAt: now.subtract(const Duration(days: 12)).toUtc(),
          endDate: Value(formatDate(now.subtract(const Duration(days: 1)))),
        ),
      );

      await controller.refresh();

      expect(bridge.pushed.single.total, 0);
      expect(bridge.pushed.single.habits, isEmpty);
    });
  });
}
