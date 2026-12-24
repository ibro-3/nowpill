import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/schema_version.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';

import 'test_database.dart';

void main() {
  late AppDatabase db;
  late HabitRepository habits;

  setUp(() {
    db = createTestDatabase();
    habits = HabitRepository(db);
  });

  tearDown(() async => db.close());

  test('interval habit persists schedule fields and goal mode', () async {
    final id = await habits.create(
      name: 'Vitamin D',
      color: 0xFF2DD4A8,
      scheduleType: HabitScheduleType.intervalDays,
      intervalDays: 3,
      endDate: '2027-01-31',
      targetAmount: 2,
      goalMode: GoalMode.atMost,
    );

    final habit = (await habits.getById(id))!;
    expect(habit.scheduleType, HabitScheduleType.intervalDays);
    expect(habit.intervalDays, 3);
    expect(habit.endDate, '2027-01-31');
    expect(habit.goalMode, GoalMode.atMost);

    final monthlyId = await habits.create(
      name: 'Rent check',
      color: 0xFF5B8DEF,
      scheduleType: HabitScheduleType.monthlyDays,
      monthDay: 15,
    );
    expect((await habits.getById(monthlyId))!.monthDay, 15);
  });

  test(
    'export is v11 and a stripped v10 payload imports with defaults',
    () async {
      final service = ExportService(db);
      final id = await habits.create(
        name: 'Vitamin D',
        color: 0xFF2DD4A8,
        scheduleType: HabitScheduleType.intervalDays,
        intervalDays: 2,
      );
      await habits.checkIn(id, formatDate(DateTime.now()));

      final json = await service.exportToString();
      final decoded = jsonDecode(json) as Map<String, Object?>;
      expect(decoded['schemaVersion'], kSchemaVersion);

      decoded['schemaVersion'] = 10;
      final data = decoded['data'] as Map<String, Object?>;
      for (final row in data['habits'] as List<Object?>) {
        final habit = row as Map<String, Object?>;
        habit.remove('intervalDays');
        habit.remove('monthDay');
        habit.remove('endDate');
        habit.remove('goalMode');
      }

      final fresh = createTestDatabase();
      addTearDown(fresh.close);
      await ExportService(fresh).importFromString(jsonEncode(decoded));

      final habit = (await fresh.select(fresh.habits).get()).single;
      expect(habit.intervalDays, isNull);
      expect(habit.monthDay, isNull);
      expect(habit.endDate, isNull);
      expect(habit.goalMode, GoalMode.atLeast);
    },
  );
}
