import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/backup_service.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/data/repositories/chat_repository.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/vacation.dart' as vacation_domain;
import 'package:nowpill/features/shell/feature_placeholders.dart';
import 'package:nowpill/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/disk_file_picker.dart';

/// End-to-end backup round-trip through the real Settings UI.
///
/// Only the platform edges are substituted: the file dialog (a D-Bus portal
/// on desktop, SAF on Android) and, on mobile, the share sheet that export
/// opens. Everything above them is production code: Settings → BackupService
/// → ExportService, with real backup bytes written to and read from real files
/// on disk.
///
/// Journey: seed → export via the Export button → verify the file → mutate
/// the database → import the saved file via the Import button + replace-all
/// confirm → verify every row is restored.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late Directory dir;
  late DiskFilePicker picker;
  late BackupService backup;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
      'settings.motionMode': 'standard',
    });
    db = AppDatabase.withExecutor(NativeDatabase.memory());
    dir = await Directory.systemTemp.createTemp('nowpill_backup_e2e_');
    picker = DiskFilePicker(dir);
    picker.install();
    // Android/iOS export through the share sheet, which the test cannot
    // dismiss. Write the shared bytes to disk instead, exactly as the
    // desktop save dialog does; BackupService and ExportService stay real.
    backup = BackupService(
      ExportService(db),
      share: ({required bytes, required fileName, required mimeType}) async {
        final file = File('${dir.path}/$fileName');
        await file.writeAsBytes(bytes);
        picker.lastSavedPath = file.path;
        return true;
      },
    );
  });

  tearDown(() async {
    picker.uninstall();
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<void> boot(WidgetTester tester) async {
    // Tall viewport keeps the whole Settings page in view (no scrolling).
    tester.view.physicalSize = const Size(420, 2100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          backupServiceProvider.overrideWith((ref) async => backup),
        ],
        child: const NowPillApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> pumpFor(WidgetTester tester, [int ms = 350]) async {
    await tester.pump();
    await tester.pump(Duration(milliseconds: ms));
  }

  testWidgets('export → mutate → import restores all data', (tester) async {
    final habits = HabitRepository(db);
    final chat = ChatRepository(db);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    // --- Seed a representative habit dataset. ---
    final habitId = await habits.create(
      name: 'Meditate',
      color: 0xFF2DD4A8,
      freezeMode: FreezeMode.manual,
    );
    await habits.update(
      (await habits.getById(
        habitId,
      ))!.copyWith(createdAt: today.subtract(const Duration(days: 10)).toUtc()),
    );
    for (var i = 2; i >= 0; i--) {
      await habits.checkIn(
        habitId,
        formatDate(today.subtract(Duration(days: i))),
      );
    }
    await habits.placeFreeze(
      habitId,
      formatDate(today.subtract(const Duration(days: 3))),
    );
    final quitId = await habits.create(
      name: 'Smoking',
      color: 0xFFFF6B5E,
      kind: HabitKind.quit,
      createdAt: today.subtract(const Duration(days: 10)),
    );
    await habits.logRelapse(
      quitId,
      formatDate(today.subtract(const Duration(days: 2))),
    );
    await habits.createVacation(
      formatDate(today.add(const Duration(days: 5))),
      formatDate(today.add(const Duration(days: 8))),
    );
    final routineId = await habits.createRoutine('Morning', 0xFF2DD4A8);
    await habits.setHabitRoutine(habitId, routineId);
    final routine = (await habits.getAllRoutines()).single;
    final scopedPeriodId = await habits.createVacation(
      formatDate(today.add(const Duration(days: 10))),
      formatDate(today.add(const Duration(days: 12))),
      allHabits: false,
    );
    final scopedPeriod = (await habits.getAllVacationPeriods()).firstWhere(
      (p) => p.id == scopedPeriodId,
    );
    await habits.replaceVacationScopes(scopedPeriod.uuid, [
      vacation_domain.VacationScope(
        periodUuid: scopedPeriod.uuid,
        targetKind: VacationTargetKind.routine,
        targetUuid: routine.uuid,
      ),
    ]);

    await chat.create('Remember the laundry');

    await boot(tester);

    // --- Export via the Settings UI. ---
    await tester.tap(find.byType(SettingsAction));
    await pumpFor(tester, 400);
    await tester.scrollUntilVisible(find.text('Export'), 300);
    await pumpFor(tester, 300);
    await tester.tap(find.text('Export'));
    await pumpFor(tester, 600);
    expect(find.text('Backup exported.'), findsOneWidget);

    // The file exists and its backup.json carries the full v16 envelope.
    expect(picker.lastSavedPath, isNotNull);
    final exported = File(picker.lastSavedPath!);
    expect(exported.existsSync(), isTrue);
    final archive = ZipDecoder().decodeBytes(await exported.readAsBytes());
    final envelopeEntry = archive.findFile('backup.json');
    expect(envelopeEntry, isNotNull);
    final envelope = jsonDecode(
      utf8.decode(envelopeEntry!.readBytes()!),
    ) as Map<String, Object?>;
    expect(envelope['schemaVersion'], kExportSchemaVersion);
    final data = envelope['data'] as Map<String, Object?>;
    expect(data['habits'], hasLength(2));
    expect(data['checkins'], hasLength(3));
    expect(data['freezes'], hasLength(1));
    expect(data['relapses'], hasLength(1));
    expect(data['vacations'], hasLength(2));
    expect(data['routines'], hasLength(1));
    expect(data['vacationScopes'], hasLength(1));
    expect(data['chatNotes'], hasLength(1));
    final habitRow = (data['habits'] as List)
        .cast<Map<String, Object?>>()
        .firstWhere((h) => h['name'] == 'Meditate');
    expect(habitRow['freezeMode'], FreezeMode.manual.index);
    final quitRow = (data['habits'] as List)
        .cast<Map<String, Object?>>()
        .firstWhere((h) => h['name'] == 'Smoking');
    expect(quitRow['kind'], HabitKind.quit.index);

    // --- Mutate the database so import has something to replace. ---
    await habits.delete(habitId); // Cascades check-ins + freezes.
    await habits.delete(quitId); // Cascades the relapse.
    await habits.deleteRoutine(routineId); // Ungroups, never deletes.
    await chat.delete((await chat.getAll()).single.id);
    expect(await chat.getAll(), isEmpty);
    expect(await habits.getAll(), isEmpty);

    // --- Import the saved file via the Settings UI. ---
    picker.nextPickPath = picker.lastSavedPath;
    await tester.scrollUntilVisible(find.text('Import'), 300);
    await pumpFor(tester, 300);
    await tester.tap(find.text('Import'));
    await pumpFor(tester, 600);

    // Replace-all confirmation summarizes the envelope.
    expect(find.text('Replace all data?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('import-confirm')));
    await pumpFor(tester, 600);
    expect(find.text('Backup restored.'), findsOneWidget);

    // --- Every row is restored, including v2 freeze data. ---
    final restoredHabits = await habits.getAll();
    expect(restoredHabits, hasLength(2));
    final restoredMeditate = restoredHabits.firstWhere(
      (h) => h.name == 'Meditate',
    );
    expect(restoredMeditate.freezeMode, FreezeMode.manual);
    final restoredQuit = restoredHabits.firstWhere((h) => h.name == 'Smoking');
    expect(restoredQuit.kind, HabitKind.quit);
    expect(await habits.getAllCheckins(), hasLength(3));
    final freezes = await habits.getAllFreezes();
    expect(freezes, hasLength(1));
    expect(await habits.getAllRelapses(), hasLength(1));
    expect(await habits.getAllVacationPeriods(), hasLength(2));
    expect((await habits.getAllRoutines()).single.name, 'Morning');
    final restoredScoped = (await habits.getAllVacationPeriods()).firstWhere(
      (p) => !p.allHabits,
    );
    expect(
      (await habits.getVacationScopes()).single.periodUuid,
      restoredScoped.uuid,
    );
    expect(
      freezes.single.date,
      formatDate(today.subtract(const Duration(days: 3))),
    );

    expect((await chat.getAll()).single.body, 'Remember the laundry');
  });

  testWidgets('invalid backup is rejected without touching the data', (
    tester,
  ) async {
    final habits = HabitRepository(db);
    await habits.create(name: 'Keep me', color: 0xFF2DD4A8);

    final bad = File('${dir.path}/bad.json');
    await bad.writeAsString('{"schemaVersion": 99}');

    await boot(tester);
    await tester.tap(find.byType(SettingsAction));
    await pumpFor(tester, 400);

    picker.nextPickPath = bad.path;
    await tester.scrollUntilVisible(find.text('Import'), 300);
    await pumpFor(tester, 300);
    await tester.tap(find.text('Import'));
    await pumpFor(tester, 600);

    // Rejected before the confirm dialog; data untouched.
    expect(find.text('Replace all data?'), findsNothing);
    expect(find.textContaining('Invalid backup:'), findsOneWidget);
    expect(await habits.getAll(), hasLength(1));
    expect((await habits.getAll()).single.name, 'Keep me');
  });
}
