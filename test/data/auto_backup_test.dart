import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/backup/auto_backup_service.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/backup_service.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/domain/schema_version.dart';

/// Rotating daily backups: one snapshot per day, keep-7 pruning, explicit
/// restore round-trip, and guarded failure paths.
void main() {
  late AppDatabase db;
  late Directory dir;
  late DateTime now;

  setUp(() {
    db = AppDatabase.withExecutor(NativeDatabase.memory(), deviceId: 'devA');
    dir = Directory.systemTemp.createTempSync('nowpill_autobackup_');
    now = DateTime(2026, 11, 23, 8);
  });
  tearDown(() async {
    await db.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  BackupService backup() => BackupService(ExportService(db));

  AutoBackupService service({int keep = 7}) => AutoBackupService(
    backup: backup(),
    directoryPath: dir.path,
    keep: keep,
    clock: () => now,
  );

  test('first run of the day writes a v16 zip snapshot', () async {
    await HabitRepository(db).create(name: 'Read', color: 1);
    final file = await service().runDailyBackup();
    expect(file, isNotNull);
    expect(file!.path, endsWith('nowpill-auto-2026-11-23.zip'));
    final archive = ZipDecoder().decodeBytes(file.readAsBytesSync());
    final entry = archive.findFile('backup.json');
    expect(entry, isNotNull);
    final decoded =
        jsonDecode(utf8.decode(entry!.readBytes()!)) as Map<String, Object?>;
    expect(decoded['schemaVersion'], kSchemaVersion);
    expect((decoded['data'] as Map)['habits'], hasLength(1));
  });

  test('second run the same day is a no-op', () async {
    final svc = service();
    final first = await svc.runDailyBackup();
    final content = first!.readAsBytesSync();
    // Data changes after the snapshot; the same-day run must not rewrite it.
    await HabitRepository(db).create(name: 'Another', color: 2);
    final second = await svc.runDailyBackup();
    expect(second, isNull);
    expect(first.readAsBytesSync(), content);
  });

  test('a new day writes a new snapshot', () async {
    final svc = service();
    await svc.runDailyBackup();
    now = DateTime(2026, 11, 24, 8);
    final next = await svc.runDailyBackup();
    expect(next, isNotNull);
    expect(next!.path, endsWith('nowpill-auto-2026-11-24.zip'));
    expect(svc.listBackups(), hasLength(2));
  });

  test('prunes beyond keep, oldest first', () async {
    final svc = service(keep: 7);
    for (var day = 10; day <= 20; day++) {
      now = DateTime(2026, 11, day, 8);
      await svc.runDailyBackup();
    }
    final files = svc.listBackups();
    expect(files, hasLength(7));
    // Kept the newest 7: Nov 14..20.
    expect(files.first.path, endsWith('nowpill-auto-2026-11-14.zip'));
    expect(files.last.path, endsWith('nowpill-auto-2026-11-20.zip'));
  });

  test('an old .json snapshot is still listed and restorable', () async {
    final habits = HabitRepository(db);
    final id = await habits.create(name: 'Read', color: 1);
    final json = await ExportService(db).exportToString();
    final legacy = File('${dir.path}/nowpill-auto-2026-11-19.json')
      ..writeAsStringSync(json);
    await habits.delete(id);

    final svc = service();
    expect(svc.listBackups().map((f) => f.path), contains(legacy.path));
    final bytes = svc.readBackup(legacy);
    await backup().restoreBytes('nowpill-auto-2026-11-19.json', bytes);
    expect((await habits.getAll()).single.name, 'Read');
  });

  test('pruning keeps the newest 7 across both extensions', () async {
    final json = await ExportService(db).exportToString();
    for (var day = 10; day <= 12; day++) {
      File('${dir.path}/nowpill-auto-2026-11-$day.json')
          .writeAsStringSync(json);
    }
    final svc = service(keep: 5);
    for (var day = 13; day <= 16; day++) {
      now = DateTime(2026, 11, day, 8);
      await svc.runDailyBackup();
    }
    final names = svc
        .listBackups()
        .map((f) => f.path.split(Platform.pathSeparator).last)
        .toList();
    expect(names, [
      'nowpill-auto-2026-11-12.json',
      'nowpill-auto-2026-11-13.zip',
      'nowpill-auto-2026-11-14.zip',
      'nowpill-auto-2026-11-15.zip',
      'nowpill-auto-2026-11-16.zip',
    ]);
  });

  test('listBackups ignores unrelated files and sorts oldest first', () async {
    File('${dir.path}/notes.txt').writeAsStringSync('hi');
    File('${dir.path}/nowpill-auto-2026-11-22.json').writeAsStringSync('{}');
    File('${dir.path}/nowpill-auto-2026-11-21.zip').writeAsStringSync('{}');
    File('${dir.path}/nowpill-auto-2026-11-20.json').writeAsStringSync('{}');
    final files = service().listBackups();
    expect(files, hasLength(3));
    expect(files.first.path, endsWith('2026-11-20.json'));
    expect(files.last.path, endsWith('2026-11-22.json'));
  });

  test('restore round-trips through replace-all', () async {
    final habits = HabitRepository(db);
    final id = await habits.create(name: 'Read', color: 1);
    await habits.checkIn(id, '2026-11-20');
    final file = await service().runDailyBackup();

    // Mutate, then restore the snapshot.
    await habits.delete(id);
    expect(await habits.getAll(), isEmpty);
    final bytes = service().readBackup(file!);
    await backup().restoreBytes(
      file.path.split(Platform.pathSeparator).last,
      bytes,
    );
    expect((await habits.getAll()).single.name, 'Read');
    expect(await habits.getAllCheckins(), hasLength(1));
  });

  test('missing documents dir is guarded (returns null, no throw)', () async {
    final svc = AutoBackupService(
      backup: backup(),
      directoryPath: '${dir.path}/does/not/exist',
      clock: () => now,
    );
    // createSync(recursive) succeeds for a nested path; force a failure by
    // pointing at a path whose parent is a file.
    final blocker = File('${dir.path}/blocker')..writeAsStringSync('x');
    final blocked = AutoBackupService(
      backup: backup(),
      directoryPath: '${blocker.path}/sub',
      clock: () => now,
    );
    expect(await blocked.runDailyBackup(), isNull);
    expect(await svc.runDailyBackup(), isNotNull);
  });

  test('summary is empty for a fresh directory', () async {
    final summary = await service().summary();
    expect(summary.hasBackup, isFalse);
    expect(summary.latest, isNull);
    expect(summary.count, 0);
    expect(summary.totalBytes, 0);
  });

  test('summary reports the newest file, count and total bytes', () async {
    final svc = service();
    now = DateTime(2026, 11, 23, 8);
    final first = await svc.runDailyBackup();
    now = DateTime(2026, 11, 24, 8);
    final second = await svc.runDailyBackup();

    final summary = await svc.summary();
    expect(summary.hasBackup, isTrue);
    expect(summary.latest!.path, second!.path);
    expect(summary.count, 2);
    expect(summary.totalBytes, first!.lengthSync() + second.lengthSync());
  });

  test("runNow overwrites today's snapshot atomically", () async {
    await HabitRepository(db).create(name: 'Read', color: 1);
    final svc = service();
    final first = await svc.runDailyBackup();
    await HabitRepository(db).create(name: 'Move', color: 2);

    final again = await svc.runNow();
    expect(again, isNotNull);
    expect(again!.path, first!.path);
    final archive = ZipDecoder().decodeBytes(again.readAsBytesSync());
    final decoded = jsonDecode(
      utf8.decode(archive.findFile('backup.json')!.readBytes()!),
    ) as Map<String, Object?>;
    expect((decoded['data'] as Map)['habits'], hasLength(2));
    expect(File('${again.path}.tmp').existsSync(), isFalse);
  });

  test('runNow is guarded like the daily run', () async {
    final blocker = File('${dir.path}/blocker')..writeAsStringSync('x');
    final blocked = AutoBackupService(
      backup: backup(),
      directoryPath: '${blocker.path}/sub',
      clock: () => now,
    );
    expect(await blocked.runNow(), isNull);
  });
}
