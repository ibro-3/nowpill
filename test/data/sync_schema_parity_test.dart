import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/domain/sync_merge.dart';

/// Sync envelopes use logical names ('checkins'), while Drift uses SQL table
/// names ('habit_checkins'). This is the one bridge the parity test needs; the
/// test below also fails if a Drift table is added or removed without it.
const Map<String, String> _syncTableToSql = {
  'habits': 'habits',
  'checkins': 'habit_checkins',
  'freezes': 'habit_freezes',
  'skips': 'habit_skips',
  'relapses': 'habit_relapses',
  'routines': 'routines',
  'vacations': 'vacation_periods',
  'vacationScopes': 'vacation_scopes',
  'chatNotes': 'chat_notes',
  'dailyNotes': 'daily_notes',
  'tombstones': 'tombstones',
};

/// Drift's default SQL column name for a Dart getter (no column in the schema
/// uses `.named()`, so the mechanical conversion is exact).
String _snake(String camel) =>
    camel.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');

/// Guards the hand-maintained mirrors of the schema: a new column or a schema
/// bump must not silently drop data in sync or export.
void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.withExecutor(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('every synced logical table maps to a real Drift table', () {
    final tables = db.allTables.map((t) => t.actualTableName).toSet();
    expect(
      _syncTableToSql.values.toSet(),
      tables,
      reason: 'a Drift table was added or removed without updating the map',
    );
  });

  test('kSyncRowKeys mirrors the Drift columns exactly', () {
    final tables = {for (final t in db.allTables) t.actualTableName: t};
    for (final entry in kSyncRowKeys.entries) {
      final sqlName = _syncTableToSql[entry.key];
      expect(sqlName, isNotNull, reason: 'no Drift table for ${entry.key}');
      final driftColumns = tables[sqlName]!.$columns
          .map((c) => c.$name)
          .toSet();
      expect(
        driftColumns,
        entry.value.map(_snake).toSet(),
        reason: 'kSyncRowKeys[${entry.key}] is out of date with $sqlName',
      );
    }
    expect(kSyncRowKeys.keys.toSet(), _syncTableToSql.keys.toSet());
  });

  test('the export schema version tracks the database schema', () {
    expect(kExportSchemaVersion, db.schemaVersion);
  });

  test('one canonical row encoder is order independent', () {
    final a = {'id': 1, 'uuid': 'u', 'updatedAt': 2, 'name': 'n'};
    final b = {'name': 'n', 'updatedAt': 2, 'uuid': 'u', 'id': 1};
    expect(canonicalSyncRow(a), canonicalSyncRow(b));
    expect(canonicalSyncRow(a), isNot(contains('"id"')));
    expect(canonicalSyncJson({'b': 1, 'a': 2}), '{"a":2,"b":1}');
  });
}
