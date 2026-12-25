# P0-3: Competitor Importers Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Import check-ins and journal data from Habitify (CSV), Daylio (CSV) and HabitKit (JSON) into NowPill beside the existing NowPill/Loop importers, auto-detected from the picked file.

**Architecture:** New pure-Dart parsers in `lib/domain/habit_importers.dart` produce the existing `CsvImportRow` (check-in-shaped sources) or a new `DaylioEntry` (journal-shaped source). `CsvImportService` gains a shared `importRows` core; a new `DaylioImportService` writes Daylio days into the v17 `daily_notes` table. Settings auto-detects the format from file content and reuses the existing confirm-then-import flow.

**Tech Stack:** Flutter/Dart 3.14+, no new dependencies (HabitKit JSON uses `dart:convert`; CSV reuses `parseCsv`).

**Spec:** `docs/competitor-gap-audit-2026-12-23.md` (P0-3) + the 2026-12-25 export-format research (summarized in Global Constraints below).

**Deferred:** TickTick import. Its tasks CSV excludes habits (habits export as a per-habit XLSX workbook), and parsing XLSX needs a new dependency (`excel` or similar). That is a separate plan with a dependency decision; do not attempt it here.

## Global Constraints

- Flutter 3.50+ / Dart 3.14+; Android and iOS shipped platforms; no new dependencies.
- Pure parsers live in `lib/domain/` with no Flutter/IO imports; unit-testable alone.
- **Habitify CSV** (research-confirmed): semicolon-delimited (`;`), header columns `Habit`, `Date`, `Total log`, `Unit`, `Status`, `Habit ID`; `Status` ∈ Completed / Skipped / Failed; `Total log` numeric. Date string format NOT confirmed by the vendor — accept `yyyy-MM-dd`, ISO timestamps, `dd/MM/yyyy` and `MM/dd/yyyy`, resolving day/month ambiguity by value (>12 first ⇒ dd/MM).
- **Daylio CSV** (research-confirmed): 8 columns `full_date,date,weekday,time,mood,activities,note_title,note`; `full_date` = `YYYY-MM-DD`; `mood` is label TEXT (no numeric score); `activities` joined by `" | "`. Older 6-column exports (`year,date,time,mood,activities,note`) must also parse.
- **HabitKit JSON** (vendor-described, inner keys NOT confirmed): top-level `formatVersion`, `habits` (id, name, …), `completions` (habit id, date, amount, note, timezone); missed days may appear as amount 0 + note. Parse leniently: accept `habitId|habit_id`, `date|day`, `amount|count`; throw `FormatException` on unrecognized shapes.
- Import must stay idempotent (re-importing the same file adds nothing new), skip future-dated and invalid rows, and count skipped rows — matching `CsvImportService.importCsv` semantics.
- Daylio moods map through a small label table to 1–5; unknown labels yield null mood with the label preserved in the note text. Never invent a score for an unrecognized label.
- All user-visible strings in all four ARBs (`app_en`, `app_es`, `app_pt`, `app_ar`) with `@key` translator descriptions; run `flutter gen-l10n`.
- Generated code is gitignored; regenerate with `dart run build_runner build` / `flutter gen-l10n`.
- No schema change: HabitKit/Habitify map to check-ins; Daylio maps to the existing v17 `daily_notes` table.

## Review Focus

- A file that matches no known format → `FormatException`, Settings shows the existing failure snackbar, database untouched (pinned by the dispatcher test in Task 4).
- A Habitify row with `Status=Skipped` or `Failed`, or an empty `Total log` → no check-in is created; the row counts as skipped (Task 1).
- Ambiguous Habitify dates like `03/04/2026` → resolved deterministically and documented by the test table (Task 1).
- A Daylio export with custom mood labels, multiple activities, or an old 6-column shape → entries still import; unknown labels never fabricate a mood score (Task 2).
- Two Daylio rows for the same date → one daily note, merged fields, no UNIQUE violation (Task 2).
- Re-importing any supported file twice → identical database state (Task 3 + existing idempotency convention).

---

### Task 1: Habitify CSV parser

**Files:**
- Modify: `lib/domain/csv_table.dart` (add an optional delimiter to `parseCsv`; default `','`)
- Create: `lib/domain/habit_importers.dart`
- Create: `test/fixtures/importers/habitify.csv` (reconstruction marked as such in a leading comment is impossible in CSV — keep it clean and document in the test)
- Test: `test/domain/habit_importers_test.dart` (create)

**Interfaces:**
- Produces:
  - `List<List<String>> parseCsv(String input, {String delimiter = ','})`
  - `List<CsvImportRow> parseHabitifyCsv(String content)` — throws `FormatException` when the header lacks `Habit` + `Status`.

- [ ] **Step 1: Write the failing test**

```dart
// test/domain/habit_importers_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/csv_table.dart';
import 'package:nowpill/domain/habit_importers.dart';

void main() {
  group('Habitify CSV', () {
    // Research-confirmed columns; date format unconfirmed, so the fixture
    // exercises the accepted formats.
    const sample = 'Habit;Date;Total log;Unit;Status;Habit ID\n'
        'Run;2026-12-24;5.5;km;Completed;h1\n'
        'Run;2026-12-25;;times;Completed;h1\n'
        'Read;15/03/2026;;pages;Completed;h2\n'
        'Read;16/03/2026;;pages;Skipped;h2\n'
        'Read;17/03/2026;;pages;Failed;h2\n';

    test('maps completed rows and skips Skipped/Failed/empty-value rows', () {
      final rows = parseHabitifyCsv(sample);
      expect(rows.map((r) => '${r.habitName}|${r.date}|${r.value}').toList(),
          ['Run|2026-12-24|5.5', 'Run|2026-12-25|1']);
    });

    test('resolves ambiguous dates by value', () {
      // Pinned rule: first > 12 ⇒ dd/MM; second > 12 ⇒ MM/dd;
      // both ≤ 12 ⇒ MM/dd; neither parses ⇒ row dropped.
      final rows = parseHabitifyCsv(
        'Habit;Date;Total log;Unit;Status;Habit ID\n'
        'X;03/04/2026;;times;Completed;h\n'
        'Y;25/12/2026;;times;Completed;h\n'
        'Z;25/13/2026;;times;Completed;h\n',
      );
      expect(rows.map((r) => r.date).toList(),
          ['2026-03-04', '2026-12-25']);
    });

    test('throws FormatException without the Habit+Status header', () {
      expect(() => parseHabitifyCsv('a;b\n1;2\n'), throwsFormatException);
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/domain/habit_importers_test.dart`
Expected: FAIL; `habit_importers.dart` does not exist.

- [ ] **Step 3: Implement**

- Add `{String delimiter = ','}` to `parseCsv`, replacing the two `ch == ','` checks with `ch == delimiter`.
- In `habit_importers.dart`: split the header on `;` (require `habit` and `status` in the lowercased header), then per row: skip `Status` not `Completed`; skip empty/zero `Total log` unless the habit has a unit-less completion — pinned rule: empty `Total log` ⇒ value `1` (full check-in), `0` or unparseable ⇒ skip; parse the date via a helper `parseFlexibleDate(String)` implementing the MM/dd-first rule above, returning `yyyy-MM-dd` or null (null ⇒ skip row).

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/domain/habit_importers_test.dart`
Expected: PASS (3 tests).

- [ ] **Step 5: Commit**

```bash
git add lib/domain/csv_table.dart lib/domain/habit_importers.dart test/domain/habit_importers_test.dart
git commit -m "feat(import): parse Habitify CSV exports"
```

---

### Task 2: Daylio CSV parser + daily-note import

**Files:**
- Create: `lib/domain/habit_importers.dart` (extend)
- Create: `lib/data/export/daylio_import_service.dart`
- Test: `test/domain/habit_importers_test.dart` (extend)
- Test: `test/data/daylio_import_service_test.dart` (create)

**Interfaces:**
- Consumes: `parseCsv` (Task 1 delimiter support not needed here; comma is fine).
- Produces:
  - `class DaylioEntry { final String date; final String? moodLabel; final List<String> activities; final String? noteTitle; final String? note; final String? time; }`
  - `List<DaylioEntry> parseDaylioCsv(String content)` — accepts the 8-column and legacy 6-column headers; throws `FormatException` otherwise.
  - `int? daylioMoodScore(String? label)` — known-label table only; unknown ⇒ null.
  - `class DaylioImportResult { final int entriesImported; final int moodsMapped; }`
  - `class DaylioImportService { DaylioImportService(this._notes); Future<DaylioImportResult> importDaylio(String content); }` (constructor takes `DailyNotesRepository`).

- [ ] **Step 1: Write the failing parser test**

```dart
  group('Daylio CSV', () {
    test('parses the 8-column export', () {
      const csv = 'full_date,date,weekday,time,mood,activities,note_title,note\n'
          '2022-10-26,October 26,Wednesday,10:00 PM,captivated,'
          'at the office | board game,Work day,Shipped the importer\n';
      final entries = parseDaylioCsv(csv);
      expect(entries.single.date, '2022-10-26');
      expect(entries.single.moodLabel, 'captivated');
      expect(entries.single.activities, ['at the office', 'board game']);
      expect(entries.single.noteTitle, 'Work day');
      expect(entries.single.note, 'Shipped the importer');
    });

    test('parses the legacy 6-column export', () {
      // Legacy shape: year,date,time,mood,activities,note where `date` is
      // "Month day". Pinned: build the date as year + parsed month/day;
      // unparsable dates drop the row.
      const csv = 'year,date,time,mood,activities,note\n'
          '2021,October 26,09:00 AM,happy,run | read,Morning log\n'
          '2021,not-a-date,09:00 AM,happy,run,dropped\n';
      final entries = parseDaylioCsv(csv);
      expect(entries, hasLength(1));
      expect(entries.single.date, '2021-10-26');
      expect(entries.single.activities, ['run', 'read']);
    });

    test('maps known mood labels and never fabricates scores', () {
      expect(daylioMoodScore('happy'), greaterThanOrEqualTo(4));
      expect(daylioMoodScore('awful'), lessThanOrEqualTo(2));
      expect(daylioMoodScore('sparklejoy'), isNull);
      expect(daylioMoodScore(null), isNull);
    });

    test('throws FormatException on unknown headers', () {
      expect(() => parseDaylioCsv('foo,bar\n1,2\n'), throwsFormatException);
    });
  });
```

- [ ] **Step 2: Write the failing service test**

```dart
// test/data/daylio_import_service_test.dart
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/daily_notes_repository.dart';

void main() {
  test('imports Daylio days into daily notes, merging same-date rows',
      () async {
    final db = AppDatabase.withExecutor(NativeDatabase.memory(), deviceId: 'devA');
    addTearDown(db.close);
    final service = DaylioImportService(DailyNotesRepository(db));

    const csv = 'full_date,date,weekday,time,mood,activities,note_title,note\n'
        '2026-12-24,December 24,Thursday,09:00 AM,happy,run | read,Title,Body\n'
        '2026-12-24,December 24,Thursday,09:00 PM,,extra,,\n';

    final result = await service.importDaylio(csv);
    expect(result.entriesImported, 1);
    expect(result.moodsMapped, 1);

    final note = await DailyNotesRepository(db).forDate('2026-12-24');
    expect(note?.mood, isNotNull);
    expect(note?.note, contains('run'));
    expect(note?.note, contains('extra'));
  });
}
```

- [ ] **Step 3: Run both tests to verify they fail**

Run: `flutter test test/domain/habit_importers_test.dart test/data/daylio_import_service_test.dart`
Expected: FAIL; symbols missing.

- [ ] **Step 4: Implement parser + service**

- Mood table (pin these values): wonderful/ecstatic/excited/captivated/great ⇒ 5; happy/good ⇒ 4; ok/okay/fine/neutral ⇒ 3; bad/low/meh/sad/tired ⇒ 2; awful/terrible/angry/stress ⇒ 1. Case-insensitive; unknown ⇒ null.
- Note text composition (pin): `activities.join(' | ')`, then note title, then note body, joined by ` — ` segments, only non-empty parts. When the daily note for the date already exists (from an earlier row or a previous import), keep the existing mood unless the new row has one, and append the new text with a newline separator (no duplicates of identical lines).
- Service loops parsed entries newest-last, calls `DailyNotesRepository.upsert` per date; counts `entriesImported` (dates touched) and `moodsMapped` (rows whose label scored).

- [ ] **Step 5: Run tests to verify they pass**

Run: `flutter test test/domain/habit_importers_test.dart test/data/daylio_import_service_test.dart`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git add lib/domain/habit_importers.dart lib/data/export/daylio_import_service.dart test/domain/habit_importers_test.dart test/data/daylio_import_service_test.dart
git commit -m "feat(import): parse Daylio CSV into daily journal notes"
```

---

### Task 3: HabitKit JSON parser + shared check-in import core

**Files:**
- Modify: `lib/domain/habit_importers.dart` (extend)
- Modify: `lib/data/export/csv_import_service.dart`
- Test: `test/domain/habit_importers_test.dart` (extend)
- Test: `test/data/csv_import_service_test.dart` (extend)

**Interfaces:**
- Consumes: `CsvImportRow`, `CsvImportService` (existing).
- Produces:
  - `List<CsvImportRow> parseHabitKitJson(String content)` — lenient key acceptance per Global Constraints; `FormatException` on unrecognized shapes; amount 0 rows become skip-free null-value rows only when a note exists, else dropped (pin: amount 0 + note ⇒ row with `value: null` and the note; amount 0 without note ⇒ dropped).
  - `CsvImportService.importRows(List<CsvImportRow> rows)` — the existing `importCsv` body moved here; `importCsv` becomes `importRows(parseHabitCsv(content))`.

- [ ] **Step 1: Write the failing tests**

```dart
  group('HabitKit JSON', () {
    test('maps habits and completions leniently', () {
      const json = '''
      {"formatVersion":2,
       "habits":[{"id":"h1","name":"Read"},{"id":"h2","name":"Run"}],
       "completions":[
         {"habit_id":"h1","day":"2026-12-24","count":1,"note":"10 pages"},
         {"habitId":"h2","date":"2026-12-24","amount":0,"note":"skip day"},
         {"habitId":"h2","date":"2026-12-25","amount":5}
       ]}
      ''';
      final rows = parseHabitKitJson(json);
      expect(rows.map((r) => '${r.habitName}|${r.date}|${r.value}').toList(),
          ['Read|2026-12-24|1', 'Run|2026-12-24|', 'Run|2026-12-25|5']);
      expect(rows.first.note, '10 pages');
      expect(rows[1].note, 'skip day');
    });

    test('throws FormatException without habits/completions', () {
      expect(() => parseHabitKitJson('{"foo":1}'), throwsFormatException);
    });
  });
```

And in `test/data/csv_import_service_test.dart`, add: importing `parseHabitifyCsv`-produced rows through `importRows` creates habits by name and is idempotent (mirror the existing idempotency test shape with a Habitify fixture string).

- [ ] **Step 2: Run tests to verify they fail**

Run: `flutter test test/domain/habit_importers_test.dart test/data/csv_import_service_test.dart`
Expected: FAIL; `parseHabitKitJson`/`importRows` missing.

- [ ] **Step 3: Implement**

- `parseHabitKitJson`: `jsonDecode`; require `habits` (List) with `name` per habit and `completions` (List, may be empty). Build `id→name`. Per completion resolve habit via `habitId|habit_id` (unknown id ⇒ skip), date via `date|day` (string `yyyy-MM-dd` preferred; integer ⇒ UTC millis), amount via `amount|count` (default 1).
- `CsvImportService`: extract the body of `importCsv` into `importRows`; keep behavior identical.

- [ ] **Step 4: Run tests to verify they pass**

Run: `flutter test test/domain/habit_importers_test.dart test/data/csv_import_service_test.dart test/data/daily_notes_sync_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/domain/habit_importers.dart lib/data/export/csv_import_service.dart test/domain/habit_importers_test.dart test/data/csv_import_service_test.dart
git commit -m "feat(import): parse HabitKit JSON and share the check-in import core"
```

---

### Task 4: Auto-detecting Settings import flow

**Files:**
- Modify: `lib/domain/habit_importers.dart` (dispatcher)
- Modify: `lib/features/settings/settings_screen.dart:334-401` (`_importCsv`)
- Modify: `lib/l10n/app_en.arb`, `app_es.arb`, `app_pt.arb`, `app_ar.arb`
- Test: `test/domain/habit_importers_test.dart` (extend)

**Interfaces:**
- Consumes: `parseHabitCsv`, `parseHabitifyCsv`, `parseDaylioCsv`, `parseHabitKitJson`.
- Produces:
  - `enum HabitImportFormat { nowpillLong, loopWide, habitifyCsv, daylioCsv, habitKitJson }`
  - `HabitImportFormat detectHabitImportFormat(String content)` — throws `FormatException('Unrecognized import format.')` when nothing matches. Detection order: trimmed content starts with `{` ⇒ HabitKit; header contains `full_date` ⇒ Daylio; legacy Daylio header (`year,date,time,mood,activities,note`) ⇒ Daylio; header contains `habit`+`status` ⇒ Habitify; else delegate to `parseHabitCsv` header rules.
  - New ARB key `daylioImported` ("Imported {count} journal days.") with `@`-description, in all four locales.

- [ ] **Step 1: Write the failing dispatcher test**

```dart
  group('format detection', () {
    test('detects each supported format and rejects unknown files', () {
      expect(detectHabitImportFormat('habit,date,value\nX,2026-01-01,1'),
          HabitImportFormat.nowpillLong);
      expect(detectHabitImportFormat('Date,Meditate\n2026-01-01,YES_MANUAL'),
          HabitImportFormat.loopWide);
      expect(
        detectHabitImportFormat('Habit;Date;Total log;Unit;Status;Habit ID\n'),
        HabitImportFormat.habitifyCsv,
      );
      expect(
        detectHabitImportFormat(
            'full_date,date,weekday,time,mood,activities,note_title,note\n'),
        HabitImportFormat.daylioCsv,
      );
      expect(detectHabitImportFormat('{"habits":[],"completions":[]}'),
          HabitImportFormat.habitKitJson);
      expect(() => detectHabitImportFormat('totally,unknown\n1,2\n'),
          throwsFormatException);
    });
  });
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/domain/habit_importers_test.dart`
Expected: FAIL; dispatcher missing.

- [ ] **Step 3: Implement dispatcher + Settings wiring**

- Implement `detectHabitImportFormat` per the Interfaces rules.
- In `_importCsv`: after picking content, `detectHabitImportFormat`; for check-in formats keep the existing confirm flow using `parseHabitCsv`-compatible row counts (for Habitify/HabitKit use their parsers' row lists); for `daylioCsv` confirm with the entry count and call `DaylioImportService`, showing `l10n.daylioImported(result.entriesImported)`. Any `FormatException` keeps the existing `csvImportFailed` snackbar path. Reuse the existing `csv-import-confirm`/`csv-import-cancel` keys.
- Add `daylioImported` to the four ARBs with descriptions; run `flutter gen-l10n`.

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/domain/habit_importers_test.dart test/features/settings_sync_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/domain/habit_importers.dart lib/features/settings/settings_screen.dart lib/l10n test/domain/habit_importers_test.dart
git commit -m "feat(import): auto-detect competitor import formats in Settings"
```

---

### Task 5: Docs and full verification

**Files:**
- Modify: `README.md` (CSV import bullet near line 111)
- Test: none new (verification task)

**Interfaces:**
- Consumes: everything above.

- [ ] **Step 1: Update README**

Extend the import bullet: "CSV import (NowPill long format or Loop's wide `Checkmarks.csv`)" becomes "CSV/JSON import (NowPill long format, Loop wide `Checkmarks.csv`, Habitify CSV, Daylio CSV, HabitKit JSON)".

- [ ] **Step 2: Run full verification**

Run: `dart run build_runner build --delete-conflicting-outputs`, `flutter gen-l10n`, `flutter analyze`, `dart format --output=none --set-exit-if-changed lib test`, `flutter test`, `python3 tool/translation_report.py`.
Expected: analyze clean, format clean, all tests pass, translation report 0 real pending.

- [ ] **Step 3: Commit**

```bash
git add README.md
git commit -m "docs(import): document competitor importers"
```
