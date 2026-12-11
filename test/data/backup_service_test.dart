import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/backup_service.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';

import 'test_database.dart';

void main() {
  late AppDatabase db;
  late BackupService backup;

  setUp(() {
    db = createTestDatabase();
    backup = BackupService(ExportService(db));
  });

  tearDown(() async {
    await db.close();
  });

  group('suggestFileName', () {
    test('formats a dated backup name', () {
      expect(
        backup.suggestFileName(DateTime(2026, 11, 23)),
        'nowpill-backup-2026-11-23.json',
      );
      expect(
        backup.suggestFileName(DateTime(2026, 1, 5)),
        'nowpill-backup-2026-01-05.json',
      );
    });
  });

  group('validate', () {
    test('accepts a real export and reports counts', () async {
      await HabitRepository(db).create(name: 'Meditate', color: 0xFF2DD4A8);
      final json = await backup.exportToString();

      final envelope = backup.validate(json);
      expect(envelope.habits, hasLength(1));
    });

    test('rejects garbage without touching the database', () async {
      await HabitRepository(db).create(name: 'Keep me', color: 0xFF2DD4A8);
      expect(
        () => backup.validate('definitely not json'),
        throwsA(isA<ImportFormatException>()),
      );
      expect(await db.select(db.habits).get(), hasLength(1));
    });
  });

  group('exportToFile', () {
    test('mobile export hands the JSON to the share seam', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      String? shared;
      final service = BackupService(
        ExportService(db),
        share: ({required bytes, required fileName, required mimeType}) async {
          shared = utf8.decode(bytes);
          expect(fileName, endsWith('.json'));
          expect(mimeType, 'application/json');
          return true;
        },
      );

      expect(await service.exportToFile(), ExportOutcome.shared);
      expect(shared, contains('"schemaVersion"'));
    });

    test('a dismissed share sheet reports cancelled', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final service = BackupService(
        ExportService(db),
        share: ({required bytes, required fileName, required mimeType}) async =>
            false,
      );

      expect(await service.exportToFile(), ExportOutcome.cancelled);
    });
  });

  group('restore', () {
    test('round-trips into a fresh database', () async {
      final habits = HabitRepository(db);
      final id = await habits.create(name: 'Read', color: 0xFF5B8DEF);
      await habits.checkIn(id, '2026-11-22');
      final json = await backup.exportToString();

      final fresh = createTestDatabase();
      addTearDown(fresh.close);
      final freshBackup = BackupService(ExportService(fresh));
      final envelope = await freshBackup.restore(json);

      expect(envelope.habits.single.name, 'Read');
      expect(await fresh.select(fresh.habits).get(), hasLength(1));
      expect(await fresh.select(fresh.habitCheckins).get(), hasLength(1));
    });

    test('replace-all wipes pre-existing rows', () async {
      await HabitRepository(db).create(name: 'Old habit', color: 0xFF2DD4A8);
      final json = await backup.exportToString();
      await HabitRepository(db).create(name: 'Extra habit', color: 0xFF2DD4A8);
      expect(await db.select(db.habits).get(), hasLength(2));

      await backup.restore(json);
      final habits = await db.select(db.habits).get();
      expect(habits, hasLength(1));
      expect(habits.single.name, 'Old habit');
    });
  });
}
