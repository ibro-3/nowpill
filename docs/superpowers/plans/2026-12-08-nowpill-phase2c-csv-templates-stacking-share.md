> **Status: shipped** (see `CHANGELOG.md`). Remaining unchecked steps are ENV-gated (device/store) and deferred; the plan is kept for history.

# NowPill Phase 2c (CSV export/import, templates + trophies, stacking, share card) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Finish the Phase 2 spec items: CSV export + CSV import (NowPill long format and Loop's wide `Checkmarks.csv`), template packs/challenges with a trophy shelf, habit stacking (schema v12), and a locally rendered shareable year card — still fully local-first.

**Architecture:** CSV parsing is pure Dart in `domain/` (no new dependency); import/export services sit beside the existing JSON backup service. Templates are a static localized catalog applied through the repository. Stacking is one nullable column (`stackedAfterUuid`) consumed by Runner ordering and the Up Next label. The share card is a `RepaintBoundary` widget captured to PNG and shared via the existing `share_plus` pattern.

**Tech Stack:** Flutter/Dart 3.14, Drift/SQLite (schema 11 → 12, export v12), `material_3_expressive` 1.2.3 (pinned), `share_plus` (existing), `file_picker` (existing), Riverpod 3 hand-written providers, `flutter gen-l10n` ARBs.

**Spec:** `docs/superpowers/specs/2026-12-08-nowpill-expressive-evolution-design.md` (Phase 2 remainder).

## Global Constraints

- Local-first only; no account/server; **no new dependencies** (CSV parser is hand-written pure Dart; Loop's ZIP-of-CSVs is not unpacked — import accepts the extracted wide `Checkmarks.csv` or NowPill long-format CSV, documented in UI copy).
- Exactly one additive migration to schema/export v12 (imports v1–v12, older payloads default `stackedAfterUuid` null).
- CSV import never overwrites: it creates-or-reuses habits by name and adds missing check-ins; future/invalid/zero rows are skipped and counted.
- Motion: existing tokens only; no new hero moments (the share card is a static render).
- New l10n keys: EN complete with descriptions; ES/PT/AR translated. Run `flutter gen-l10n`.
- Gates per task: `flutter analyze`, format on touched files, targeted tests; full `flutter test` at the end.

## Review Focus

- CSV quoting: habit names with commas/quotes/newlines round-trip (NowPill export → import).
- Loop wide values: `YES_MANUAL`/`YES_AUTO` = done, `NO`/`UNKNOWN`/empty = not done, numerics = measurable amounts; anything else is skipped, never guessed.
- Importing the same file twice is idempotent (second run adds 0 check-ins).
- Stacking cycles (A after B, B after A via edits/sync) must not hang the Runner sort.
- Share-card capture on a screen with animations frozen: capture must not depend on live tickers.

---

### Task 1: CSV export + import (NowPill long + Loop wide)

**Files:**
- Create: `lib/domain/csv_table.dart` — `parseCsv(String) → List<List<String>>` (quoted fields, `""` escapes, CRLF/LF); `CsvImportRow` (habitName, date, value, mood, completedAt, note); `parseHabitCsv(String)` detecting (a) NowPill long header `habit,date,value,mood,completed_at[,note]`, (b) Loop wide header `Date,<habit names…>`; throws `FormatException` otherwise
- Create: `lib/data/export/csv_import_service.dart` — `CsvImportResult { habitsCreated, habitsReused, checkinsAdded, rowsSkipped }`; `importCsv(String)` find-or-create by name (case-insensitive), palette-cycled colors, skip future/invalid/zero-value rows, mood/completedAt applied on success
- Modify: `lib/data/export/export_service.dart` — `toCsvString()` long-format export (habit,date,value,mood,completed_at), RFC-4180 quoting
- Modify: `lib/data/export/backup_service.dart` — `exportCsvToFile()` (mirror `exportToFile`: share sheet mobile, save dialog desktop, download web), `pickCsvFile()`
- Modify: `lib/features/settings/settings_screen.dart` — Export CSV / Import CSV buttons + confirm dialog + result snackbar in the Data card
- Modify: l10n ARBs — `exportCsv`, `importCsv`, `csvImportConfirm`, `csvImported`, `csvImportFailed`
- Test: `test/domain/csv_table_test.dart`, `test/data/csv_import_service_test.dart`

**Interfaces:**
- Produces: `List<List<String>> parseCsv(String)`; `List<CsvImportRow> parseHabitCsv(String)`; `CsvImportService(HabitRepository).importCsv(String) → Future<CsvImportResult>`; `ExportService.toCsvString() → Future<String>`.

- [x] **Step 1: Write failing tests** — parser: quoted commas/quotes/CRLF; long format rows; Loop wide YES/NO/UNKNOWN/numeric mapping. Service: creates habits+checkins, reuses by name, second import adds 0, future/zero rows skipped+c counted, mood applied. Export: header + quoting round-trip through parser.
- [x] **Step 2: Run — FAIL.** [ ] **Step 3: Implement.** [ ] **Step 4: Run targeted suites — PASS.**

### Task 2: Template packs + trophy shelf

**Files:**
- Create: `lib/features/habits/templates.dart` — localized catalog: 3 packs (Morning calm / Move more 28-day challenge with end dates / Evening wind-down), each a routine name + habit specs (name, iconKey, schedule fields, optional target)
- Create: `lib/features/habits/templates_sheet.dart` — pack list (title, habit count, challenge badge), Add applies via repository (routine + habits in one go, snackbar on success); guard against duplicate pack application by name match
- Modify: `lib/features/shell/feature_placeholders.dart` — `TemplatesAction` app-bar action (consistent with existing actions)
- Modify: `lib/features/habits/habits_screen.dart` — add the action when not selecting
- Modify: `lib/domain/insights_engine.dart` — `trophyThresholds` const [7,14,28,60,100,180,365] + `earnedTrophies(int bestStreak) → List<int>`
- Create: `lib/features/stats/widgets/trophy_shelf_card.dart` — per-habit rows (best streak ≥7) with earned-threshold trophy icons; inserted in Stats supporting list
- Modify: l10n ARBs — template pack/habit names, `templatesTitle`, `templateAdded`, `trophyShelfTitle`, `trophyDays`
- Test: `test/features/templates_test.dart` (apply pack creates routine+habits with end dates for challenge), `test/domain/trophy_test.dart` (in risk_partner test file or new)

**Interfaces:**
- Produces: `earnedTrophies(int) → List<int>`; `showTemplatesSheet(BuildContext)`; `TemplatesAction` widget.

- [x] **Step 1: Write failing tests.** [ ] **Step 2: Run — FAIL.** [ ] **Step 3: Implement.** [ ] **Step 4: Run — PASS.**

### Task 3: Habit stacking (schema v12)

**Files:**
- Modify: `lib/data/db/tables.dart` — `Habits.stackedAfterUuid` (text, nullable)
- Modify: `lib/data/db/app_database.dart` — schemaVersion 12; guarded `_migrateToV12`
- Modify: `lib/data/repositories/habit_repository.dart` — `create(..., stackedAfterUuid)`, `setStackedAfter(int habitId, String? habitUuid)`
- Modify: `lib/data/export/export_service.dart` — v12 (v<12 rows gain null), `lib/domain/sync_merge.dart` — habits keys + envelope 12; update version-pin tests 11 → 12
- Modify: `lib/features/runner/runner_steps.dart` — stable topological order: a habit whose `stackedAfterUuid` names another step sorts after it; cycles fall back to original order (never hang)
- Modify: `lib/features/habits/habit_editor_sheet.dart` — "Stack after" chip picker (None + other active habits by name, single-select)
- Modify: `lib/features/today/widgets/up_next_card.dart` + `today_screen.dart` — optional `stackedAfterName` subtitle when the predecessor is due and unchecked today
- Regenerate: `dart run build_runner build`
- Test: `test/data/schema_v12_test.dart` (mirror v11), runner order unit tests in `test/features/runner_steps_test.dart`

**Interfaces:**
- Consumes: Task 1/2 schema patterns.
- Produces: `Habit.stackedAfterUuid`; `computeRunnerSteps` ordering guarantee above.

- [x] **Step 1: Write failing tests.** [ ] **Step 2: Run — FAIL.** [ ] **Step 3: Implement + regen.** [ ] **Step 4: Run targeted suites — PASS.**

### Task 4: Shareable year card

**Files:**
- Create: `lib/features/stats/widgets/year_share_card.dart` — `YearShareCard` (pure presentational: year, check-ins count, best streak, active habits, active-days heatmap grid from `Set<String>` dates) + `showYearShareDialog(context, ref)` preview with Share button capturing the card via `RepaintBoundary` → PNG → `SharePlus` (existing backup-service pattern)
- Modify: `lib/features/stats/stats_providers.dart` — `yearShareDataProvider` (current calendar year: checkins count, active days set, best streak across habits, active habit count)
- Modify: `lib/features/stats/stats_screen.dart` — share app-bar action opening the dialog
- Modify: l10n ARBs — `shareYearCard`, `shareYearSubject`
- Test: `test/features/year_share_card_test.dart` (card renders key figures; dialog opens)

**Interfaces:**
- Produces: `YearShareData` record/class from `yearShareDataProvider`; `YearShareCard({required data})`.

- [x] **Step 1: Write failing test.** [ ] **Step 2: Run — FAIL.** [ ] **Step 3: Implement.** [ ] **Step 4: Run — PASS.**

### Task 5: Verification sweep + docs

- [x] **Step 1:** `flutter analyze` clean; full format clean; full `flutter test` PASS.
- [x] **Step 2:** Update `CHANGELOG.md`, `README.md` (CSV templates/stacking/share features; backup v12), spec Phase 2 completion note (Phase 3/4 remain).

## Self-review notes

- Spec coverage: CSV export/import ✔ (T1, Loop-wide + NowPill-long; Loop ZIP/.db documented limitation), templates ✔, challenges ✔ (end-dated packs), trophy shelf ✔ (T2), stacking ✔ (T3; reminder-trigger stacking deferred — ordering + Up Next label shipped), shareable year card ✔ (T4).
- Review Focus items map to tests: quoting round-trip (T1), Loop value mapping (T1 parser tests), idempotent re-import (T1 service test), stacking cycle (T3 runner tests), static capture (T4 renders card without tickers by construction).
