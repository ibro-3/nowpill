> **Status: shipped** (see `CHANGELOG.md`). Remaining unchecked steps are ENV-gated (device/store) and deferred; the plan is kept for history.

# NowPill Phase 2a (Schema v10: timestamps, mood, skip-days, usual-time insights) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Land the single additive schema-v10 jump (check-in timestamp + mood, explicit skip-days) and build the first features on it: optional mood capture, skip-a-day from Today/detail, and usual-completion-time insights with an adaptive reminder suggestion.

**Architecture:** New columns/table follow the freezes pattern end-to-end (DAO → repository → export envelope → sync merge keys → undo snapshot). Skip neutrality is introduced once, as `neutralDaysProvider` (vacation-paused ∪ skipped), feeding the streak/score/insight engines that already accept a neutral-days set. Insights additions are pure functions over check-in rows, surfaced through two small providers so `HabitInsight` consumers elsewhere stay untouched.

**Tech Stack:** Flutter/Dart 3.14, Drift/SQLite (schema 9 → 10), `material_3_expressive` 1.2.3 (pinned), Riverpod 3 hand-written providers, `flutter gen-l10n` ARBs.

**Spec:** `docs/superpowers/specs/2026-12-08-nowpill-expressive-evolution-design.md` (Phase 2 section), narrowed by the Phase 2a scope below. Remaining Phase 2 items (interval/at-most schedules, stacking, templates/challenges, CSV/Loop import, share card) become follow-up plans; they build on this schema where needed.

## Global Constraints

- Local-first only; no account/server; no new dependencies.
- Exactly one additive migration: DB schema 10, export schema 10 (imports v1–v10; older payloads upgrade with nulls).
- Existing streak/score semantics are unchanged for rows without the new data (null timestamp/mood, no skips).
- Motion: only `MotionScope` tokens; no new hero moments. Mood sheet and dialogs use existing M3E components.
- ≥48dp targets; emphasized type only for selection/actions/headlines; `on*` roles for foregrounds.
- New l10n keys: EN complete with `@key` descriptions; ES/PT/AR translated for the same keys. Run `flutter gen-l10n`.
- Gates per task: `flutter analyze`, `dart format --set-exit-if-changed` on touched files, targeted tests; full `flutter test` at the end.

## Review Focus

- Backfilled check-ins (past dates) must store `completedAt == null` — stamping "now" on a past day would poison usual-time insights.
- Measurable partial updates (amount stepper) must not wipe an existing mood/completedAt.
- A skipped day that also has a check-in (devices disagree) must be harmless: check-in wins in engines (skip is only a neutral set).
- Importing a v9 payload (no new keys) and syncing with a v9-shaped envelope (missing keys) must converge, not oscillate.
- Undoing a habit delete must restore skips and clear their tombstones like every other child table.
- Skipping "today" from Today must not leave the habit stuck in the progress ring denominator.

---

### Task 1: Schema v10 data layer

**Files:**
- Modify: `lib/data/db/tables.dart` — `HabitCheckins.completedAt` (nullable UTC-millis), `HabitCheckins.mood` (nullable int 1–5), new `HabitSkips` table mirroring `HabitFreezes` (uuid, updatedAt, habitId FK cascade, habitUuid, date, createdAt, unique habit+date)
- Modify: `lib/data/db/app_database.dart` — `@DriftDatabase` adds `HabitSkips`; `schemaVersion` 10; migration `from < 10`: add both columns + create table
- Modify: `lib/data/db/daos/habits_dao.dart` — accessor tables add `HabitSkips`; `checkIn` passes `completedAt`/`mood` through on the measurable update path; new `setCheckinMood(habitId, date, mood)` (strictly-newer stamp); `watchSkips/getSkips/getAllSkips/placeSkip/removeSkip` mirroring freezes; `deleteHabit` tombstones skips (`habit_skips`)
- Modify: `lib/data/repositories/habit_repository.dart` — `checkIn(..., {DateTime? completedAt})` defaults to now-UTC when `date` is the local today and null otherwise; `setCheckinMood`, `skipDay`, `unskipDay`, `watchSkips`, `watchAllSkips`, `getSkips`; `deleteWithUndo` snapshot gains skips
- Modify: `lib/data/repositories/undo_delete.dart` — `HabitUndoSnapshot.skips` + restore branch
- Modify: `lib/data/export/export_service.dart` — `kExportSchemaVersion` 10; envelope `skips` list (collect/toJson/fromJson; v<10 checkin rows gain null `completedAt`/`mood`); `applyMerged` upserts skips with habit-id remap; `_replaceAll` deletes/inserts skips
- Modify: `lib/domain/sync_merge.dart` — `kSyncChildTables` + `kSyncParentRefs` gain `skips`; `kSyncRowKeys` checkins gain `completedAt`/`mood`, new `skips` key set; dedupe `skips` by habitUuid+date; merged envelope `schemaVersion` 10
- Regenerate: `dart run build_runner build`
- Test: `test/data/schema_v10_test.dart`

**Interfaces:**
- Produces: `HabitCheckin.completedAt (DateTime?)`, `HabitCheckin.mood (int?)`, `HabitSkip` row type; repository `Future<int> skipDay(int habitId, String date)`, `Future<int> unskipDay(int habitId, String date)`, `Future<bool> setCheckinMood(int habitId, String date, int? mood)`.

- [x] **Step 1: Write failing tests** — check-in today stamps `completedAt`; backfill (yesterday) leaves it null; measurable amount update preserves mood; `setCheckinMood` round-trips and stamps `updatedAt`; `skipDay` idempotent, `unskipDay` removes; export→import round-trip preserves mood/completedAt/skips; a hand-stripped v9 payload (new keys removed, version 9) imports with nulls.
- [x] **Step 2: Run** — expect FAIL (missing columns/table/methods).
- [x] **Step 3: Implement** per Files above; regenerate Drift code.
- [x] **Step 4: Run** targeted tests + existing export/backup/sync tests — expect PASS (update only assertions that pin the schema version number itself).

### Task 2: Skip neutrality plumbing + entry points

**Files:**
- Modify: `lib/features/habits/habit_providers.dart` — `habitSkipsProvider` (family), `allSkipsProvider`, `neutralDaysProvider` (same key as `pausedDaysProvider`: vacation ∪ skipped-for-habitUuid); streak/score/insight providers feed `neutralDaysProvider`; `pausedTodayHabitIdsProvider` also includes habits skipped today
- Modify: `lib/features/today/today_screen.dart` — tile `Dismissible` gains `endToStart`: confirm → `skipDay` (unchecked rows only) + undo snackbar; background icon `skip_next` on the trailing side
- Modify: `lib/features/habits/habit_detail_screen.dart` — tapping a skipped day unskips; tapping a missed day in manual mode offers Skip in the choice dialog (`_DayChoice.skip`, always listed); heatmaps receive neutral days (skipped render neutral)
- Test: `test/features/habit_skip_test.dart` (provider-level: streak/score unchanged across a skipped day vs. a miss), extend `test/features/today_up_next_test.dart` (swipe-left skips today; habit leaves the ring denominator; undo restores)
- L10n: `skipDay`, `daySkipped` (snackbar), reuse existing undo strings where present

**Interfaces:**
- Consumes: Task 1 `skipDay/unskipDay/watchSkips/watchAllSkips`; existing `pausedDaysProvider` key type `PausedDaysKey`.
- Produces: `neutralDaysProvider`; skipped today behaves exactly like vacation-paused today on Today (disclosure section).

- [x] **Step 1: Write failing tests.**
- [x] **Step 2: Run** — expect FAIL.
- [x] **Step 3: Implement** providers; switch the three engine call sites; detail/Today entry points.
- [x] **Step 4: Run** targeted + streak/score/insight suites — expect PASS.

### Task 3: Mood capture

**Files:**
- Create: `lib/features/habits/mood_sheet.dart` — `showMoodSheet(context)` returning `Future<int?>` (1–5) via `M3EDialog` with five ≥48dp sentiment icon buttons (semantics labels from l10n)
- Modify: `lib/features/today/today_screen.dart` — long-press a checked tile (`M3ECard.onLongPress` via `_TodayHabitTile.onLongPress`) opens the sheet for the selected day and writes `setCheckinMood`
- Modify: l10n ARBs — `moodTitle`, `moodClear`, `mood1`…`mood5`
- Test: widget test in `test/features/today_up_next_test.dart` (long-press checked tile → pick mood 4 → row persisted; choosing clear resets to null)

**Interfaces:**
- Consumes: Task 1 `setCheckinMood`; `M3EIcons.sentiment*` constants.

- [x] **Step 1: Write failing test.** [ ] **Step 2: Run — FAIL.** [ ] **Step 3: Implement.** [ ] **Step 4: Run — PASS.**

### Task 4: Usual-time + mood insights, adaptive reminder suggestion

**Files:**
- Modify: `lib/domain/insights_engine.dart` — append pure helpers: `int? usualCompletionHour(List<DateTime> completedAtLocal, {int minSamples = 5})` (median local hour; null when fewer than minSamples or empty) and `double? averageMood(List<int?> moods)` (null-safe mean; null when no values)
- Modify: `lib/features/habits/habit_providers.dart` — `habitUsualHourProvider`, `habitAverageMoodProvider` (family<int>) derived from `habitCheckinsProvider` rows (non-null `completedAt` → toLocal; non-null `mood`)
- Modify: `lib/features/habits/widgets/habit_insights_card.dart` — optional `usualHour`, `averageMood`, `onSetSuggestedReminder` fields; rows: schedule icon + "Usually done around {time}", mood icon + "Average mood {value}" when present, tonal "Remind me then" button only when the callback is supplied
- Modify: `lib/features/habits/habit_detail_screen.dart` — pass usual hour/mood; suggestion callback writes `reminderTime` = today at that hour (UTC) via repository update when the habit has no reminder yet
- Modify: l10n ARBs — `insightUsualTime`, `insightAverageMood`, `insightSetReminder`
- Test: `test/domain/completion_insights_test.dart`; widget coverage via existing insights-card tests if present

**Interfaces:**
- Consumes: Task 1 `completedAt`/`mood` columns.
- Produces: `usualCompletionHour`, `averageMood` (exact names above).

- [x] **Step 1: Write failing tests** — median hour (odd/even sample counts), below-minimum returns null, empty returns null; average mood ignores nulls, all-null returns null.
- [x] **Step 2: Run — FAIL.** [ ] **Step 3: Implement.** [ ] **Step 4: Run — PASS.**

### Task 5: Verification sweep + docs

- [x] **Step 1:** `flutter analyze` clean; full `dart format --set-exit-if-changed` clean.
- [x] **Step 2:** full `flutter test` PASS.
- [x] **Step 3:** Update `CHANGELOG.md` Unreleased, `README.md` (schema/backup v10, imports v1–v10; mood/skip insights bullets), spec Phase 2 note recording the 2a/2b split.

## Self-review notes

- Spec coverage: check-in timestamps ✔ (T1), mood ✔ (T1+T3), skip-as-neutral ✔ (T1+T2), usual-time/adaptive reminder ✔ (T4). Deferred to Phase 2b plans: interval/at-most schedules, stacking, templates/challenges/trophies, CSV/Loop import, share card, correlation insights beyond usual-hour/mood averages.
- Review Focus items map to tests: backfill null timestamp (T1), mood preserved on amount update (T1), v9 import/sync convergence (T1 + existing sync suite), undo restore (existing undo tests extended by T1 snapshot change), skipped-today denominator (T2 Today test).
