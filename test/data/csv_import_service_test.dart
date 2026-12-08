import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/csv_import_service.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/domain/date_utils.dart';

import 'test_database.dart';

void main() {
  late AppDatabase db;
  late HabitRepository habits;
  late CsvImportService importer;

  setUp(() {
    db = createTestDatabase();
    habits = HabitRepository(db);
    importer = CsvImportService(habits);
  });

  tearDown(() async => db.close());

  final today = formatDate(DateTime.now());
  final yesterday = formatDate(
    DateTime.now().subtract(const Duration(days: 1)),
  );

  test('creates habits and check-ins; re-import is idempotent', () async {
    final csv =
        'habit,date,value,mood,completed_at\n'
        'Read,$yesterday,10,4,\n'
        'Read,$today,5,,\n'
        'Run,$today,,,\n';

    final first = await importer.importCsv(csv);
    expect(first.habitsCreated, 2);
    expect(first.checkinsAdded, 3);

    final second = await importer.importCsv(csv);
    expect(second.habitsCreated, 0);
    expect(second.checkinsAdded, 0);

    final all = await habits.getAll();
    expect(all.map((h) => h.name), containsAll(['Read', 'Run']));
    final read = all.firstWhere((h) => h.name == 'Read');
    final rows = await habits.getCheckins(read.id);
    expect(rows, hasLength(2));
    expect(rows.firstWhere((r) => r.date == yesterday).mood, 4);
  });

  test('reuses an existing habit by name (case-insensitive)', () async {
    await habits.create(name: 'Meditate', color: 0xFF2DD4A8);

    final result = await importer.importCsv(
      'habit,date,value\nmeditate,$today,\n',
    );

    expect(result.habitsCreated, 0);
    expect(result.habitsReused, 1);
    expect(result.checkinsAdded, 1);
  });

  test('future and zero-value rows are skipped and counted', () async {
    final result = await importer.importCsv(
      'habit,date,value\n'
      'Run,2999-01-01,1\n'
      '"Foo, Bar",$today,0\n'
      'Run,$today,2\n',
    );

    expect(result.checkinsAdded, 1);
    expect(result.rowsSkipped, 2);
    // A habit whose only rows are skipped is not created.
    final all = await habits.getAll();
    expect(all.map((h) => h.name), isNot(contains('Foo, Bar')));
  });

  test('NowPill CSV export round-trips through the importer', () async {
    final id = await habits.create(name: 'Foo, Bar', color: 0xFF2DD4A8);
    await habits.checkIn(id, yesterday, amount: 3);
    await habits.setCheckinMood(id, yesterday, 5);

    final csv = await ExportService(db).toCsvString();
    expect(csv, contains('"Foo, Bar"'));

    final fresh = createTestDatabase();
    addTearDown(fresh.close);
    final freshHabits = HabitRepository(fresh);
    final result = await CsvImportService(freshHabits).importCsv(csv);

    expect(result.checkinsAdded, 1);
    final imported = (await freshHabits.getAll()).single;
    expect(imported.name, 'Foo, Bar');
    final row = (await freshHabits.getCheckins(imported.id)).single;
    expect(row.amount, 3);
    expect(row.mood, 5);
  });
}
