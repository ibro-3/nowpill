import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/backup_service.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/data/repositories/chat_repository.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:path/path.dart' as p;

import 'test_database.dart';

/// Decodes a zip produced by [BackupService.exportZipBytes].
Archive decodeZip(Uint8List bytes) => ZipDecoder().decodeBytes(bytes);

/// Builds a zip from entry name → text content.
Uint8List zipOf(Map<String, String> entries) {
  final archive = Archive();
  entries.forEach((name, content) {
    archive.addFile(ArchiveFile.string(name, content));
  });
  return ZipEncoder().encodeBytes(archive);
}

void main() {
  late AppDatabase db;
  late BackupService backup;
  late Directory root;
  late Directory voiceDir;

  setUp(() {
    db = createTestDatabase();
    root = Directory.systemTemp.createTempSync('nowpill_backup_');
    voiceDir = Directory(p.join(root.path, 'voice'))
      ..createSync(recursive: true);
    backup = BackupService(
      ExportService(db),
      voiceDirectoryPath: voiceDir.path,
    );
  });

  tearDown(() async {
    await db.close();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  group('suggestFileName', () {
    test('formats a dated backup name', () {
      expect(
        backup.suggestFileName(DateTime(2026, 11, 23)),
        'nowpill-backup-2026-11-23.zip',
      );
      expect(
        backup.suggestFileName(DateTime(2026, 1, 5)),
        'nowpill-backup-2026-01-05.zip',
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
    test('mobile export hands the zip to the share seam', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      Uint8List? shared;
      final service = BackupService(
        ExportService(db),
        share: ({required bytes, required fileName, required mimeType}) async {
          shared = bytes;
          expect(fileName, endsWith('.zip'));
          expect(mimeType, 'application/zip');
          return true;
        },
      );

      expect(await service.exportToFile(), ExportOutcome.shared);
      expect(decodeZip(shared!).findFile('backup.json'), isNotNull);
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

  group('zip backups', () {
    test('exportZipBytes packs backup.json and referenced audio', () async {
      final first = File(p.join(voiceDir.path, 'memo.m4a'))
        ..writeAsBytesSync([1, 2, 3]);
      final second = File(p.join(voiceDir.path, 'memo2.m4a'))
        ..writeAsBytesSync([4, 5]);
      final chat = ChatRepository(db);
      await chat.create('', audioPath: first.path, transcript: 'buy milk');
      await chat.create('', audioPath: second.path, transcript: 'call mom');
      await chat.create(
        '',
        audioPath: p.join(voiceDir.path, 'gone.m4a'),
        transcript: 'missing audio',
      );

      final archive = decodeZip(await backup.exportZipBytes());
      expect(archive.findFile('backup.json'), isNotNull);
      expect(archive.findFile('voice/memo.m4a')!.readBytes(), [1, 2, 3]);
      expect(archive.findFile('voice/memo2.m4a')!.readBytes(), [4, 5]);
      expect(archive.findFile('voice/gone.m4a'), isNull);
    });

    test('exportZipBytes skips a memo whose audio is gone', () async {
      final missing = File(p.join(voiceDir.path, 'gone.m4a'));
      await ChatRepository(db)
          .create('', audioPath: missing.path, transcript: 'still here');

      final archive = decodeZip(await backup.exportZipBytes());
      expect(archive.findFile('voice/gone.m4a'), isNull);
    });

    test('restoreBytes imports notes and writes the audio back', () async {
      final audio = File(p.join(voiceDir.path, 'memo.m4a'))
        ..writeAsBytesSync([7, 8]);
      await ChatRepository(db)
          .create('', audioPath: audio.path, transcript: 'remember me');
      final zip = await backup.exportZipBytes();

      final fresh = createTestDatabase();
      addTearDown(fresh.close);
      final freshVoice = Directory(p.join(root.path, 'fresh-voice'))
        ..createSync(recursive: true);
      final freshBackup = BackupService(
        ExportService(fresh),
        voiceDirectoryPath: freshVoice.path,
      );

      final envelope = await freshBackup.restoreBytes(
        'nowpill-backup-2026-11-23.zip',
        zip,
      );
      expect(envelope.chatNotes.single.transcript, 'remember me');
      expect(File(p.join(freshVoice.path, 'memo.m4a')).readAsBytesSync(), [
        7,
        8,
      ]);
    });

    test('restoreBytes repoints audio at the current voice directory', () async {
      final oldDir = Directory(p.join(root.path, 'old-voice'))
        ..createSync(recursive: true);
      final oldPath = p.join(oldDir.path, 'memo.m4a');
      File(oldPath).writeAsBytesSync([1, 2, 3]);
      await ChatRepository(db)
          .create('', audioPath: oldPath, transcript: 'remember me');
      // Export as the old install would have: its container was the voice dir.
      final oldBackup = BackupService(
        ExportService(db),
        voiceDirectoryPath: oldDir.path,
      );
      final zip = await oldBackup.exportZipBytes();

      final envelope = await backup.restoreBytes('backup.zip', zip);

      // The portable envelope keeps the old path...
      expect(envelope.chatNotes.single.audioPath, oldPath);
      // ...but this device's note points at the restored copy.
      final note = (await ChatRepository(db).getAll()).single;
      expect(note.audioPath, p.join(voiceDir.path, 'memo.m4a'));
      expect(note.transcript, 'remember me');
      expect(File(p.join(voiceDir.path, 'memo.m4a')).existsSync(), isTrue);
    });

    test(
      'restoreBytes keeps the path of a memo whose audio is missing',
      () async {
        final missing = p.join(root.path, 'old-voice', 'gone.m4a');
        await ChatRepository(db)
            .create('', audioPath: missing, transcript: 'still here');
        final zip = await backup.exportZipBytes(); // No audio entry.

        final envelope = await backup.restoreBytes('backup.zip', zip);

        final note = (await ChatRepository(db).getAll()).single;
        expect(note.audioPath, missing);
        expect(note.transcript, 'still here');
        expect(envelope.chatNotes.single.audioPath, missing);
      },
    );

    test('restoreBytes still accepts a plain JSON payload', () async {
      await HabitRepository(db).create(name: 'Read', color: 1);
      final json = await backup.exportToString();

      final fresh = createTestDatabase();
      addTearDown(fresh.close);
      final freshBackup = BackupService(ExportService(fresh));
      await freshBackup.restoreBytes(
        'nowpill-backup-2026-11-23.json',
        Uint8List.fromList(utf8.encode(json)),
      );
      expect(await fresh.select(fresh.habits).get(), hasLength(1));
    });

    test('restoreBytes handles a zip without audio', () async {
      await HabitRepository(db).create(name: 'Read', color: 1);
      final zip = await backup.exportZipBytes();

      final fresh = createTestDatabase();
      addTearDown(fresh.close);
      final freshBackup = BackupService(ExportService(fresh));
      await freshBackup.restoreBytes('backup.zip', zip);
      expect((await fresh.select(fresh.habits).get()).single.name, 'Read');
    });

    test('a malformed backup.json throws and keeps the database', () async {
      await HabitRepository(db).create(name: 'Keep me', color: 1);
      final zip = zipOf({'backup.json': 'definitely not json'});

      await expectLater(
        backup.restoreBytes('bad.zip', zip),
        throwsA(isA<ImportFormatException>()),
      );
      expect(await db.select(db.habits).get(), hasLength(1));
    });

    test('a zip without backup.json is rejected', () async {
      final zip = zipOf({'voice/memo.m4a': 'audio'});
      await expectLater(
        backup.restoreBytes('bad.zip', zip),
        throwsA(isA<ImportFormatException>()),
      );
    });

    test('unsafe entries are rejected and never written', () async {
      final json = await backup.exportToString();
      for (final name in [
        '../evil.txt',
        'other/evil.m4a',
        'voice/../evil.m4a',
        'voice/sub/evil.m4a',
      ]) {
        final zip = zipOf({'backup.json': json, name: 'evil'});
        await expectLater(
          backup.restoreBytes('bad.zip', zip),
          throwsA(isA<ImportFormatException>()),
          reason: name,
        );
      }
      expect(File(p.join(root.path, 'evil.txt')).existsSync(), isFalse);
      expect(File(p.join(voiceDir.path, 'evil.m4a')).existsSync(), isFalse);
      expect(Directory(p.join(voiceDir.path, 'sub')).existsSync(), isFalse);
    });

    test('a missing audio file does not fail the restore', () async {
      await ChatRepository(db).create(
        '',
        audioPath: p.join(voiceDir.path, 'gone.m4a'),
        transcript: 'transcript survives',
      );
      final zip = await backup.exportZipBytes();

      final envelope = await backup.restoreBytes('backup.zip', zip);
      expect(envelope.chatNotes.single.transcript, 'transcript survives');
    });
  });
}
