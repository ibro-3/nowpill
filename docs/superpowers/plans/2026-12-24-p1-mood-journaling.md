# P1: Standalone Mood & Journaling Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let users record a daily mood and journal entry even on days with no habit check-ins, and include those entries in stats, search, backups and cross-device sync.

**Architecture:** A new `daily_notes` table (schema v17) holds one local-day row with optional mood (1–5) and free-text note, with sync identity and tombstones like every other synced table. Check-in moods remain intact for backwards compatibility; `moodInsightProvider` merges the two sources so standalone mood days feed the existing mood correlation and trend. The old "mood is only recorded on check-in days" caption is replaced.

**Tech Stack:** Flutter/Dart 3.14+, Drift/SQLite, Riverpod, existing M3E UI, ARB l10n.

**Spec:** `docs/competitor-gap-audit-2026-12-23.md` (P1 item 8: standalone mood and journaling)

## P1 sequencing

This is the first P1 plan; it is self-contained and fully testable on Linux. The remaining P1 items each need their own plan: automation surface (9), challenge journeys (10), routine-runner depth (14), health breadth (11), habits+to-dos calendar (5), location reminders (7), wearables (12), guided programs (13), social accountability (15), rewards (10).

## Global Constraints

- Flutter 3.50+ / Dart 3.14+; Android and iOS are the shipped platforms.
- No new dependencies.
- Schema version 16 → 17 (`lib/domain/schema_version.dart`); backup imports must keep accepting v1–v17; v1–v16 payloads must import with no daily notes.
- Every new table must be registered in `@DriftDatabase`, `_syncTableToSql` in `test/data/sync_schema_parity_test.dart`, `kSyncParentTables` + `kSyncRowKeys` in `lib/domain/sync_merge.dart`, `ExportService.collect`/`applyMerged`, and `kSyncTableOrder` (or equivalent parent/child ordering) so sync and backup stay lossless.
- Every synced row carries `uuid` and `updatedAt`; deletes write tombstones.
- All user-visible strings change in all four ARBs (`app_en`, `app_es`, `app_pt`, `app_ar`) together; run `flutter gen-l10n` afterwards.
- Generated code (`*.g.dart`, `*.freezed.dart`, `*.drift.dart`, l10n classes) is gitignored; regenerate with `dart run build_runner build` and `flutter gen-l10n`.
- Mood values are 1–5; a null mood is valid for a note-only day. One row per `date` (`yyyy-MM-dd`).
- No AI, no account, no cloud service; all data stays local-first.

## File Structure

| File | Responsibility |
| --- | --- |
| `lib/domain/schema_version.dart` | bump to 17 |
| `lib/data/db/tables.dart` | `DailyNotes` table |
| `lib/data/db/app_database.dart` | register table + `_migrateToV17` |
| `lib/data/db/daos/daily_notes_dao.dart` | DAO for upsert/watch/delete of daily notes |
| `lib/data/repositories/daily_notes_repository.dart` | repository with provider |
| `lib/data/repositories/providers.dart` | expose `dailyNotesRepositoryProvider` |
| `lib/domain/sync_merge.dart` | table name and row keys |
| `lib/data/export/export_service.dart` | collect/apply + v<17 upgrade |
| `lib/features/journal/daily_note_sheet.dart` | mood + note editor sheet |
| `lib/features/journal/daily_note_providers.dart` | mood insight and day-note providers |
| `lib/features/journal/daily_note_card.dart` | Stats card (mood + recent entries) |
| `lib/features/stats/widgets/mood_card.dart` | merge standalone moods into the insight |
| `lib/features/search/search_screen.dart` | include daily notes in search (if present) |
| `lib/core/router/app_router.dart` | route for the journal sheet (if present) |
| `lib/l10n/app_{en,es,pt,ar}.arb` | new strings |

## Review Focus

- A user logs a mood on a day with zero check-ins → Stats mood bands and weekly trend include that day; the caption no longer says mood is check-in-only.
- A user writes only a note (no mood) → it appears in the journal/search and exports/backups, but does not inject a fake mood value.
- Replacing a day's entry → one row per date, no duplicate rows, and the row's `updatedAt` advances so sync converges.
- Clearing mood and note → deletes the row and writes a tombstone so other devices remove it too.
- Importing a v16 (or older) backup → succeeds with zero daily notes; importing a v17 envelope with missing keys normalizes to null.
- 2× text scale and RTL → the editor and card remain readable; new ARB keys exist in all four languages.

---

### Task 1: Schema v17 — `daily_notes` table, DAO and migration

**Files:**
- Modify: `lib/domain/schema_version.dart`
- Modify: `lib/data/db/tables.dart`
- Modify: `lib/data/db/app_database.dart`
- Create: `lib/data/db/daos/daily_notes_dao.dart`
- Test: `test/data/daily_notes_schema_test.dart` (create)

**Interfaces:**
- Produces:
  - `const int kSchemaVersion = 17`
  - `class DailyNotes extends Table` with columns: `id` (autoIncrement), `uuid` (unique, syncUuid.v4), `updatedAt` (UtcMillisConverter, clientDefault), `date` (text, unique), `mood` (int nullable), `note` (text nullable)
  - `class DailyNotesDao` with:
    - `Future<void> upsert({required String date, int? mood, String? note})`
    - `Future<DailyNote?> forDate(String date)`
    - `Stream<List<DailyNote>> watchAll()`
    - `Future<void> delete(String date)` (writes a tombstone with `sourceTable: 'dailyNotes'`)
  - `class DailyNote` (plain data class in the DAO file) with fields `id`, `uuid`, `updatedAt`, `date`, `mood`, `note`
  - Migration `_migrateToV17(Migrator m)` creates `daily_notes` when absent (table guard, matching v10–v16).

- [ ] **Step 1: Write the failing test**

```dart
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/domain/schema_version.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('schema version is 17', () {
    expect(kSchemaVersion, 17);
  });

  test('v16 database upgrades to v17 with daily_notes', () async {
    final raw = sqlite3.openInMemory();
    raw.execute('PRAGMA user_version = 16');
    raw.execute('''
      CREATE TABLE habits (
        id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL, notes TEXT, icon_key TEXT NOT NULL DEFAULT 'spark',
        color INTEGER NOT NULL, schedule_type INTEGER NOT NULL, weekdays TEXT,
        target_per_week INTEGER, target_amount REAL, reminder_time INTEGER,
        freeze_mode INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL,
        archived_at INTEGER, sort_order INTEGER NOT NULL DEFAULT 0,
        uuid TEXT UNIQUE, updated_at INTEGER, routine_id INTEGER,
        interval_days INTEGER, month_day INTEGER, end_date INTEGER,
        goal_mode INTEGER, stacked_after_uuid TEXT, health_metric INTEGER,
        timed INTEGER NOT NULL DEFAULT 0
      )
    ''');
    // Minimal stubs for the other v16 tables so Drift's migration sees a v16 db.
    for (final name in [
      'habit_checkins', 'habit_freezes', 'habit_skips', 'habit_relapses',
      'routines', 'vacation_periods', 'vacation_scopes', 'chat_notes',
      'tombstones',
    ]) {
      raw.execute('CREATE TABLE $name (id INTEGER PRIMARY KEY)');
    }
    final db = AppDatabase.withExecutor(raw, deviceId: 'devA');
    addTearDown(db.close);

    expect(db.schemaVersion, 17);
    final cols = await db.customSelect('PRAGMA table_info(daily_notes)').get();
    expect(cols.map((r) => r.read<String>('name')).toSet(), {
      'id', 'uuid', 'updated_at', 'date', 'mood', 'note',
    });
  });

  test('upsert replaces one row per date and delete writes a tombstone',
      () async {
    final db = AppDatabase.withExecutor(NativeDatabase.memory(), deviceId: 'devA');
    addTearDown(db.close);

    await db.dailyNotesDao.upsert(
      date: '2026-12-24', mood: 4, note: 'Calm morning',
    );
    final first = await db.dailyNotesDao.forDate('2026-12-24');
    expect(first?.mood, 4);
    expect(first?.note, 'Calm morning');

    await db.dailyNotesDao.upsert(date: '2026-12-24', mood: 5, note: 'Great');
    final rows = await db.dailyNotesDao.watchAll().first;
    expect(rows, hasLength(1));
    expect(rows.single.mood, 5);
    expect(rows.single.uuid, first!.uuid);

    await db.dailyNotesDao.delete('2026-12-24');
    expect(await db.dailyNotesDao.forDate('2026-12-24'), isNull);
    final tomb = await (db.select(db.tombstones)
          ..where((t) => t.sourceTable.equals('dailyNotes')))
        .get();
    expect(tomb, hasLength(1));
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/data/daily_notes_schema_test.dart`
Expected: FAIL; `DailyNotes` / `dailyNotesDao` / `kSchemaVersion == 17` missing.

- [ ] **Step 3: Implement the table, DAO and migration**

Follow the exact field patterns in `lib/data/db/tables.dart` (`ChatNotes`) and `lib/data/db/daos/chat_notes_dao.dart`:
- `DailyNotes` with `uniqueKeys => [{date}]`.
- `DailyNotesDao.upsert`: use `onConflictUpdate` on `date` so `uuid` is preserved, `updatedAt` is stamped, and `mood`/`note` are `Value(mood)` / `Value(note)` (so clearing them writes null, not absent); insert a fresh `uuid` on first insert.
- `DailyNotesDao.delete`: delete the row by `date` and insert a `TombstonesCompanion` with `uuid: row.uuid`, `sourceTable: 'dailyNotes'`, `deviceId: db.deviceId`, `deletedAt: now` (mirror the existing DAO's tombstone pattern).
- `AppDatabase`: add `DailyNotes` to `@DriftDatabase.tables`, `DailyNotesDao` to `daos`, and call `_migrateToV17` when `from < 17` in `onUpgrade`.

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/data/daily_notes_schema_test.dart`
Expected: PASS (3 tests).

- [ ] **Step 5: Commit**

```bash
git add lib/domain/schema_version.dart lib/data/db/tables.dart lib/data/db/app_database.dart lib/data/db/daos/daily_notes_dao.dart test/data/daily_notes_schema_test.dart
git commit -m "feat(mood): add schema v17 daily_notes table and DAO"
```

---

### Task 2: Sync, export and schema parity

**Files:**
- Modify: `lib/domain/sync_merge.dart`
- Modify: `lib/data/export/export_service.dart`
- Modify: `test/data/sync_schema_parity_test.dart`
- Modify: `test/data/migration_matrix_test.dart` (add v17 fixture)
- Modify: `test/data/backup_round_trip_test.dart` (v16 → v17 import)
- Test: `test/data/daily_notes_sync_test.dart` (create)

**Interfaces:**
- Consumes: `DailyNotes` / `DailyNotesDao` (Task 1).
- Produces:
  - `'dailyNotes'` in `kSyncParentTables`, `_syncTableToSql`, `kSyncRowKeys` with `['id', 'uuid', 'updatedAt', 'date', 'mood', 'note']`, and `ExportEnvelope.dailyNotes`/`toJson()`.
  - `ExportService._collect()` includes `dailyNotes`; `applyMerged()` calls `_applyTable` for `_db.dailyNotes` and `_replaceAll` deletes/inserts it.
  - v<17 import defaults `dailyNotes` to an empty list.

- [ ] **Step 1: Write the failing test**

```dart
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/export/export_service.dart';
import 'package:nowpill/domain/sync_merge.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('daily notes round-trip through a v17 envelope', () async {
    final db = AppDatabase.withExecutor(NativeDatabase.memory(), deviceId: 'devA');
    addTearDown(db.close);
    await db.dailyNotesDao.upsert(
      date: '2026-12-24', mood: 3, note: 'Steady day',
    );

    final envelope = await ExportService(db).collect();
    final json = envelope.toJson();
    expect(json['schemaVersion'], 17);
    expect((json['data']! as Map)['dailyNotes'], hasLength(1));

    final other = AppDatabase.withExecutor(NativeDatabase.memory(), deviceId: 'devB');
    addTearDown(other.close);
    await ExportService(other).applyMerged(json['data']! as Map<String, Object?>);
    final imported = await other.dailyNotesDao.forDate('2026-12-24');
    expect(imported?.mood, 3);
    expect(imported?.note, 'Steady day');
  });

  test('v16 import without dailyNotes succeeds', () async {
    final db = AppDatabase.withExecutor(NativeDatabase.memory(), deviceId: 'devA');
    addTearDown(db.close);
    await db.dailyNotesDao.upsert(date: '2026-12-24', mood: 5);

    final json = (await ExportService(db).collect()).toJson();
    json['schemaVersion'] = 16;
    (json['data']! as Map).remove('dailyNotes');

    final other = AppDatabase.withExecutor(NativeDatabase.memory(), deviceId: 'devB');
    addTearDown(other.close);
    final parsed = ExportEnvelope.fromJson(json);
    await ExportService(other).applyMerged(parsed.toJson()['data']! as Map<String, Object?>);
    expect(await other.dailyNotesDao.watchAll().first, isEmpty);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/data/daily_notes_sync_test.dart test/data/sync_schema_parity_test.dart`
Expected: FAIL; parity map lacks `dailyNotes` and export omits it.

- [ ] **Step 3: Wire the table into sync, export and parity tests**

Mirror `chatNotes` handling in `lib/data/export/export_service.dart` and `lib/domain/sync_merge.dart`:
- `kSyncParentTables` gains `'dailyNotes'` (parents before children).
- `kSyncRowKeys['dailyNotes']` lists the exact Drift columns.
- `ExportEnvelope` gains `dailyNotes` (default `const []`), `_collect()` includes it, `applyMerged()` adds `_applyTable(_db.dailyNotes, merged.dailyNotes, ...)`, and `_replaceAll` deletes/inserts it.
- `ExportEnvelope.fromJson` defaults missing `dailyNotes` to `[]` for `version < 17`.
- `_syncTableToSql` gains `'dailyNotes': 'daily_notes'`.
- Add a v17 fixture to `test/data/migration_matrix_test.dart` alongside the v16 one; keep v16 expectations valid.

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/data/daily_notes_sync_test.dart test/data/sync_schema_parity_test.dart test/data/migration_matrix_test.dart test/data/backup_round_trip_test.dart test/domain/sync_merge_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/domain/sync_merge.dart lib/data/export/export_service.dart test/data/sync_schema_parity_test.dart test/data/migration_matrix_test.dart test/data/backup_round_trip_test.dart test/data/daily_notes_sync_test.dart
git commit -m "feat(mood): include daily notes in backup and sync"
```

---

### Task 3: Merge standalone moods into mood insights

**Files:**
- Modify: `lib/features/stats/stats_providers.dart`
- Modify: `lib/features/stats/widgets/mood_card.dart`
- Modify: `lib/l10n/app_en.arb`, `app_es.arb`, `app_pt.arb`, `app_ar.arb`
- Test: `test/features/stats_mood_standalone_test.dart` (create)

**Interfaces:**
- Consumes: `dailyNotesRepositoryProvider` (Task 1), `moodInsightProvider` (existing).
- Produces: `moodInsightProvider` includes standalone daily-note moods; new l10n key `statsMoodCaption` describes both sources.

- [ ] **Step 1: Write the failing test**

`moodInsightProvider` is a synchronous `Provider<MoodInsight>` (not a
FutureProvider). Seed a database with no habits and no check-ins, insert a
daily note with `mood: 5` for today's date (`formatDate(DateTime.now())`),
then read `container.read(moodInsightProvider)` and assert `insight.days == 1`
and `insight.moodDays.single.mood == 5`. Mirror the provider setup of
`test/features/stats_mood_test.dart` if one exists.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/features/stats_mood_standalone_test.dart`
Expected: FAIL; `moodInsightProvider` ignores daily notes.

- [ ] **Step 3: Combine check-in moods and daily-note moods**

In `moodInsightProvider` (`lib/features/stats/stats_providers.dart:322-380`),
watch `dailyNotesRepositoryProvider.watchAll()`, filter rows to
`windowStartKey..todayKey`, and set `moodsByDay[entry.date] = [entry.mood]`
for non-null moods **after** the check-in loop so a standalone daily-note mood
wins when both exist on the same day. Keep `moodInsightProvider`'s return type
`Provider<MoodInsight>` unchanged. Update `statsMoodCaption` in all four ARBs
to say mood can be logged on any day, with or without a check-in.

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/features/stats_mood_standalone_test.dart test/features/stats_screen_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/features/stats/stats_providers.dart lib/features/stats/widgets/mood_card.dart lib/l10n/app_en.arb lib/l10n/app_es.arb lib/l10n/app_pt.arb lib/l10n/app_ar.arb test/features/stats_mood_standalone_test.dart
git commit -m "feat(mood): feed standalone mood into stats insights"
```

---

### Task 4: Daily note editor and Stats entry point

**Files:**
- Create: `lib/features/journal/daily_note_sheet.dart`
- Create: `lib/features/journal/daily_note_providers.dart`
- Modify: `lib/core/router/app_router.dart`
- Modify: `lib/features/stats/stats_screen.dart`
- Modify: `lib/l10n/app_en.arb`, `app_es.arb`, `app_pt.arb`, `app_ar.arb`
- Test: `test/features/daily_note_sheet_test.dart` (create)

**Interfaces:**
- Consumes: `dailyNotesRepositoryProvider` (Task 1), `moodInsightProvider` (Task 3).
- Produces:
  - `DailyNoteSheet(date: String)` — a modal bottom sheet with a 1–5 mood selector (clearable) and a multi-line note field, Save and Clear actions.
  - A named route `/journal` (optional `?date=yyyy-MM-dd`) that opens `DailyNoteSheet` for that date (today by default).
  - A Stats entry point (button in `MoodCard`) that opens `/journal`.
  - New ARB keys: `journalTitle`, `journalMoodPrompt`, `journalNoteHint`, `journalSave`, `journalClear`, `journalSaved`, `journalOpen`, `mood1`…`mood5` (existing).

- [ ] **Step 1: Write the failing test**

```dart
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/features/journal/daily_note_sheet.dart';

import '../helpers/test_localizations.dart';

void main() {
  testWidgets('saves a mood and note on a day with no check-ins', (tester) async {
    final db = AppDatabase.withExecutor(NativeDatabase.memory(), deviceId: 'devA');
    addTearDown(db.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: M3ETheme(
            data: M3EThemeData.light(),
            child: const DailyNoteSheet(date: '2026-12-24'),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Great'));
    await tester.enterText(find.byType(TextField), 'Good walk');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final saved = await db.dailyNotesDao.forDate('2026-12-24');
    expect(saved?.mood, 5);
    expect(saved?.note, 'Good walk');
  });
}
```

Use the exact English strings from `app_en.arb` for the mood 5 label and the Save button.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/features/daily_note_sheet_test.dart`
Expected: FAIL; `DailyNoteSheet` does not exist.

- [ ] **Step 3: Implement the editor, route and Stats entry point**

- `DailyNoteSheet` is a `ConsumerStatefulWidget` seeded from `dailyNotesRepositoryProvider.forDate(date)`; mood uses the same 1–5 chips as `lib/features/habits/mood_sheet.dart`, note uses the project's M3E text field, Save calls `upsert`, Clear calls `delete` and closes.
- Register `/journal` in `app_router.dart` using the app's existing route pattern; parse `date` via `deep_link_parser.dart` if query params are used.
- Add a "Journal" button in `MoodCard` that navigates to `/journal` (or opens the sheet directly via `showModalBottomSheet` following the codebase's existing sheet pattern).

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/features/daily_note_sheet_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/features/journal lib/core/router/app_router.dart lib/features/stats/stats_screen.dart lib/l10n test/features/daily_note_sheet_test.dart
git commit -m "feat(mood): add standalone daily journal sheet"
```

---

### Task 5: Search, docs and full verification

**Files:**
- Modify: `lib/features/search/search_screen.dart` (or `lib/domain/search.dart`, whichever owns search matching)
- Modify: `README.md`
- Test: `test/domain/search_test.dart` (extend) or `test/features/search_screen_test.dart`

**Interfaces:**
- Consumes: `dailyNotesRepositoryProvider` (Task 1).
- Produces: daily-note text appears in search results with tap-through to `/journal?date=…`.

- [ ] **Step 1: Write the failing test**

Read `test/features/search_screen_test.dart` and add a test mirroring its
chat-note test: seed a daily note containing a unique term, then assert the
search provider returns a daily-note result with `date == '2026-12-24'`.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/features/search_screen_test.dart`
Expected: FAIL; daily notes are not searched.

- [ ] **Step 3: Add daily notes to search and update README**

Extend search matching to include `dailyNotes` rows, tap-through to
`/journal?date=…`. In `README.md`, update the Search and Stats bullets to
mention standalone mood/journal entries.

- [ ] **Step 4: Run full verification**

Run: `dart run build_runner build --delete-conflicting-outputs`,
`flutter gen-l10n`, `flutter analyze`,
`dart format --output=none --set-exit-if-changed lib test`, `flutter test`,
`python3 tool/translation_report.py`.
Expected: analyze clean, format clean, all tests pass, translation report
shows no new missing entries.

- [ ] **Step 5: Commit**

```bash
git add lib/features/search lib/domain/search.dart README.md test/features/search_screen_test.dart
git commit -m "feat(mood): surface journal notes in search"
```
