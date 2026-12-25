import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/schema_version.dart';

import 'test_database.dart';

void main() {
  late AppDatabase db;
  late HabitRepository habits;

  setUp(() {
    db = createTestDatabase();
    habits = HabitRepository(db);
  });

  tearDown(() async => db.close());

  test('healthMetric persists and defaults to null', () async {
    final plain = await habits.create(name: 'Read', color: 0xFF5B8DEF);
    expect((await habits.getById(plain))!.healthMetric, isNull);

    final steps = await habits.create(
      name: 'Walk',
      color: 0xFF2DD4A8,
      targetAmount: 5000,
      healthMetric: HealthMetric.steps,
    );
    expect((await habits.getById(steps))!.healthMetric, HealthMetric.steps);
  });

  test('export is v16 and a stripped v12 payload imports with null', () async {
    final service = ExportService(db);
    await habits.create(name: 'Read', color: 0xFF5B8DEF);

    final json = await service.exportToString();
    final decoded = jsonDecode(json) as Map<String, Object?>;
    expect(decoded['schemaVersion'], kSchemaVersion);

    decoded['schemaVersion'] = 12;
    final data = decoded['data'] as Map<String, Object?>;
    for (final row in data['habits'] as List<Object?>) {
      (row as Map<String, Object?>).remove('healthMetric');
    }

    final fresh = createTestDatabase();
    addTearDown(fresh.close);
    await ExportService(fresh).importFromString(jsonEncode(decoded));

    final habit = (await fresh.select(fresh.habits).get()).single;
    expect(habit.healthMetric, isNull);
  });
}
