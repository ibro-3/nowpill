import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/data/repositories/chat_repository.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/domain/enums.dart';

import 'test_database.dart';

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

  Future<void> seed() async {
    final habits = HabitRepository(db);

    final habitId = await habits.create(
      name: 'Hydrate',
      color: 0xFF2DD4A8,
      scheduleType: HabitScheduleType.weekdays,
      weekdays: [1, 2, 3, 4, 5],
    );
    await habits.checkIn(habitId, '2026-11-20');
    await habits.checkIn(habitId, '2026-11-21');
  }

  group('export', () {
    test('produces a valid versioned envelope', () async {
      await seed();
      final json = await service.exportToString();
      final decoded = jsonDecode(json) as Map<String, Object?>;
      expect(decoded['schemaVersion'], kExportSchemaVersion);
      expect(decoded['exportedAt'], isA<int>());
      final data = decoded['data'] as Map<String, Object?>;
      expect((data['habits'] as List).length, 1);
      expect((data['checkins'] as List).length, 2);
    });
  });

  group('import round-trip', () {
    test('restores all rows into a fresh database', () async {
      await seed();
      final json = await service.exportToString();

      final fresh = createTestDatabase();
      addTearDown(fresh.close);
      final freshService = ExportService(fresh);
      await freshService.importFromString(json);

      expect(await fresh.select(fresh.habits).get(), hasLength(1));
      expect(await fresh.select(fresh.habitCheckins).get(), hasLength(2));

      final habit = (await fresh.select(fresh.habits).get()).single;
      expect(habit.weekdays, [1, 2, 3, 4, 5]);
    });

    test('replace-all removes pre-existing data', () async {
      await seed();
      final json = await service.exportToString();

      // Add extra data that should be wiped on import.
      await HabitRepository(db)
          .create(name: 'Should be removed', color: 0xFF2DD4A8);
      expect(await db.select(db.habits).get(), hasLength(2));

      await service.importFromString(json);
      final habits = await db.select(db.habits).get();
      expect(habits, hasLength(1));
      expect(habits.single.name, 'Hydrate');
    });

    test('preserves explicit ids and links', () async {
      await seed();
      final json = await service.exportToString();
      final fresh = createTestDatabase();
      addTearDown(fresh.close);
      await ExportService(fresh).importFromString(json);

      final habit = (await fresh.select(fresh.habits).get()).single;
      final checkins = await fresh.select(fresh.habitCheckins).get();
      expect(checkins.every((c) => c.habitId == habit.id), isTrue);
    });

    test(
      'v8 payload with real rows imports habits/chat, ignores tasks',
      () async {
        // Start from a genuine current export (habits, check-ins, a chat note),
        // downgrade it to a v8 envelope, and inject legacy task data.
        await seed();
        await ChatRepository(db).create('a thought worth keeping');
        final decoded =
            jsonDecode(await service.exportToString()) as Map<String, Object?>;
        decoded['schemaVersion'] = 8;
        final data = decoded['data'] as Map<String, Object?>;
        data['tasks'] = [
          {'id': 1, 'title': 'Legacy task'},
        ];
        data['subtasks'] = <Object?>[];
        data['taskLists'] = <Object?>[];
        data['tags'] = <Object?>[];
        data['taskTags'] = <Object?>[];

        final fresh = createTestDatabase();
        addTearDown(fresh.close);
        final envelope = await ExportService(fresh)
            .importFromString(jsonEncode(decoded));

        expect(envelope.schemaVersion, kExportSchemaVersion);
        expect(await fresh.select(fresh.habits).get(), hasLength(1));
        expect(await fresh.select(fresh.habitCheckins).get(), hasLength(2));
        final notes = await fresh.select(fresh.chatNotes).get();
        expect(notes.single.body, 'a thought worth keeping');
      },
    );
  });

  group('parseEnvelope (validate without writing)', () {
    test('returns the envelope without touching the database', () async {
      await seed();
      final json = await service.exportToString();
      final before = await db.select(db.habits).get();

      final envelope = service.parseEnvelope(json);
      expect(envelope.habits, hasLength(1));
      expect(envelope.checkins, hasLength(2));

      final after = await db.select(db.habits).get();
      expect(after.length, before.length);
    });

    test('throws on invalid payloads', () {
      expect(
        () => service.parseEnvelope('not json'),
        throwsA(isA<ImportFormatException>()),
      );
      expect(
        () => service.parseEnvelope('{"schemaVersion": 999}'),
        throwsA(isA<ImportFormatException>()),
      );
    });
  });

  group('import validation', () {
    test('rejects invalid JSON', () async {
      expect(
        () => service.importFromString('not json'),
        throwsA(isA<ImportFormatException>()),
      );
    });

    test('rejects unsupported schema version', () async {
      final payload = jsonEncode({
        'schemaVersion': 999,
        'exportedAt': 0,
        'data': {
          'tasks': <Object?>[],
          'subtasks': <Object?>[],
          'tags': <Object?>[],
          'taskTags': <Object?>[],
          'habits': <Object?>[],
          'checkins': <Object?>[],
        },
      });
      expect(
        () => service.importFromString(payload),
        throwsA(isA<ImportFormatException>()),
      );
    });

    test('rejects missing data lists', () async {
      final payload = jsonEncode({
        'schemaVersion': kExportSchemaVersion,
        'exportedAt': 0,
        'data': {'tasks': <Object?>[]},
      });
      expect(
        () => service.importFromString(payload),
        throwsA(isA<ImportFormatException>()),
      );
    });

    test('failed import leaves database untouched', () async {
      await seed();
      final before = await db.select(db.habits).get();
      expect(
        () => service.importFromString('{"schemaVersion": 999}'),
        throwsA(isA<ImportFormatException>()),
      );
      final after = await db.select(db.habits).get();
      expect(after.length, before.length);
    });
  });
}
