import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/domain/date_utils.dart';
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

  final todayKey = formatDate(DateTime.now());
  final yesterdayKey = formatDate(
    DateTime.now().subtract(const Duration(days: 1)),
  );

  test('check-in today stamps completedAt; backfill does not', () async {
    final id = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);

    await habits.checkIn(id, todayKey);
    await habits.checkIn(id, yesterdayKey);

    final rows = await habits.getCheckins(id);
    final byDate = {for (final r in rows) r.date: r};
    expect(byDate[todayKey]!.completedAt, isNotNull);
    expect(byDate[yesterdayKey]!.completedAt, isNull);
  });

  test('measurable amount update preserves mood', () async {
    final id = await habits.create(
      name: 'Water',
      color: 0xFF5B8DEF,
      targetAmount: 3,
    );
    await habits.checkIn(id, todayKey, amount: 1);
    expect(await habits.setCheckinMood(id, todayKey, 4), isTrue);

    await habits.checkIn(id, todayKey, amount: 2);

    final row = (await habits.getCheckins(id)).single;
    expect(row.amount, 2);
    expect(row.mood, 4);
    expect(row.completedAt, isNotNull);
  });

  test('setCheckinMood stamps a newer updatedAt and can clear', () async {
    final id = await habits.create(name: 'Read', color: 0xFF5B8DEF);
    await habits.checkIn(id, todayKey);
    final before = (await habits.getCheckins(id)).single;

    expect(await habits.setCheckinMood(id, todayKey, 2), isTrue);
    final after = (await habits.getCheckins(id)).single;
    expect(after.mood, 2);
    expect(
      after.updatedAt.millisecondsSinceEpoch,
      greaterThan(before.updatedAt.millisecondsSinceEpoch),
    );

    expect(await habits.setCheckinMood(id, todayKey, null), isTrue);
    expect((await habits.getCheckins(id)).single.mood, isNull);
    expect(await habits.setCheckinMood(id, '1999-01-01', 3), isFalse);
  });

  test('skipDay is idempotent and unskipDay removes it', () async {
    final id = await habits.create(name: 'Run', color: 0xFFFF6B5E);

    final first = await habits.skipDay(id, todayKey);
    final second = await habits.skipDay(id, todayKey);
    expect(first, greaterThan(0));
    expect(second, -1);
    expect(await habits.getSkips(id), hasLength(1));

    expect(await habits.unskipDay(id, todayKey), 1);
    expect(await habits.getSkips(id), isEmpty);
    expect(await habits.unskipDay(id, todayKey), 0);
  });

  test('export round-trip preserves mood, completedAt and skips', () async {
    final service = ExportService(db);
    final id = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    await habits.checkIn(id, todayKey);
    await habits.setCheckinMood(id, todayKey, 5);
    await habits.skipDay(id, yesterdayKey);

    final json = await service.exportToString();
    final decoded = jsonDecode(json) as Map<String, Object?>;
    expect(decoded['schemaVersion'], kSchemaVersion);
    final data = decoded['data'] as Map<String, Object?>;
    expect(data['skips'], isA<List<Object?>>());
    expect(data['skips'] as List<Object?>, hasLength(1));

    final fresh = createTestDatabase();
    addTearDown(fresh.close);
    await ExportService(fresh).importFromString(json);

    final rows = await fresh.select(fresh.habitCheckins).get();
    expect(rows.single.mood, 5);
    expect(rows.single.completedAt, isNotNull);
    expect(await fresh.select(fresh.habitSkips).get(), hasLength(1));
  });

  test('a v9 payload without the new keys imports with nulls', () async {
    final service = ExportService(db);
    final id = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    await habits.checkIn(id, todayKey);

    final decoded =
        jsonDecode(await service.exportToString()) as Map<String, Object?>;
    decoded['schemaVersion'] = 9;
    final data = decoded['data'] as Map<String, Object?>;
    data.remove('skips');
    for (final row in data['checkins'] as List<Object?>) {
      (row as Map<String, Object?>).remove('completedAt');
      row.remove('mood');
    }

    final fresh = createTestDatabase();
    addTearDown(fresh.close);
    await ExportService(fresh).importFromString(jsonEncode(decoded));

    final rows = await fresh.select(fresh.habitCheckins).get();
    expect(rows.single.mood, isNull);
    expect(rows.single.completedAt, isNull);
    expect(await fresh.select(fresh.habitSkips).get(), isEmpty);
  });
}
