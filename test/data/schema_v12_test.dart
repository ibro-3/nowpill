import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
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

  test('stackedAfterUuid persists and clears', () async {
    final first = await habits.create(name: 'Brush teeth', color: 0xFF2DD4A8);
    final second = await habits.create(
      name: 'Floss',
      color: 0xFF5B8DEF,
      stackedAfterUuid: (await habits.getById(first))!.uuid,
    );

    expect(
      (await habits.getById(second))!.stackedAfterUuid,
      (await habits.getById(first))!.uuid,
    );

    expect(await habits.setStackedAfter(second, null), isTrue);
    expect((await habits.getById(second))!.stackedAfterUuid, isNull);
  });

  test('export is v12 and a stripped v11 payload imports with null', () async {
    final service = ExportService(db);
    await habits.create(name: 'Floss', color: 0xFF5B8DEF);

    final json = await service.exportToString();
    final decoded = jsonDecode(json) as Map<String, Object?>;
    expect(decoded['schemaVersion'], kSchemaVersion);

    decoded['schemaVersion'] = 11;
    final data = decoded['data'] as Map<String, Object?>;
    for (final row in data['habits'] as List<Object?>) {
      (row as Map<String, Object?>).remove('stackedAfterUuid');
    }

    final fresh = createTestDatabase();
    addTearDown(fresh.close);
    await ExportService(fresh).importFromString(jsonEncode(decoded));

    final habit = (await fresh.select(fresh.habits).get()).single;
    expect(habit.stackedAfterUuid, isNull);
  });
}
