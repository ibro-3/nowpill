> **Status: shipped** (see `CHANGELOG.md`). Remaining unchecked steps are ENV-gated (device/store) and deferred; the plan is kept for history.

# NowPill Phase 2b (Schedule completeness + risk/partner insights) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Schema v11 schedule completeness — every-N-days and monthly-day schedules, an optional end date, and at-most measurable goals — plus streak-risk surfacing and a completion-partner insight.

**Architecture:** `HabitSchedule` gains interval/month-day/end-date fields with the anchor being the habit's created date; all engines already consume `isDueOn`, so they inherit the new schedules. `GoalMode` (atLeast/atMost) threads through the single `dayMeetsGoal` helper and the day-based streak/score loops (elapsed due days with no log are implicitly met for atMost). Insights additions are pure functions over existing snapshots.

**Tech Stack:** Flutter/Dart 3.14, Drift/SQLite (schema 10 → 11, export v11), `material_3_expressive` 1.2.3 (pinned), Riverpod 3 hand-written providers, `flutter gen-l10n` ARBs.

**Spec:** `docs/superpowers/specs/2026-12-08-nowpill-expressive-evolution-design.md` (Phase 2, split 2a/2b recorded there).

## Global Constraints

- Local-first only; no new dependencies. Exactly one additive migration to schema/export v11 (imports v1–v11).
- Enum appends only: `HabitScheduleType.intervalDays` (3), `.monthlyDays` (4), new `GoalMode { atLeast, atMost }` — existing int indices are stable.
- Existing streak/score semantics unchanged for pre-v11 habits (defaults: daily fields null, goalMode atLeast).
- atMost is a day-based, measurable-only concept: the editor only offers it with a numeric goal on a day-based schedule; weekly-target replay keeps atLeast semantics (documented in code).
- Motion: existing tokens only; no new hero moments.
- New l10n keys: EN complete with `@key` descriptions; ES/PT/AR translated. Run `flutter gen-l10n`.
- Gates per task: `flutter analyze`, format on touched files, targeted tests; full `flutter test` at the end.

## Review Focus

- Interval anchor: due every N days counting the creation day as day 0; editing the interval later does not re-anchor (anchor stays the created date) — tests pin this.
- End date is inclusive; after it the habit is simply never due (no streak break, no score decay, no reminders).
- atMost elapsed unlogged due days count as met in streak/score/insights, but today unlogged stays pending; over-limit logged days count as misses.
- Sync/export convergence for pre-v11 rows (missing keys → null/atLeast), same rule as v10.
- Monthly day is clamped by construction to 1–28 so every month has it (no Feb-31 surprises).

---

### Task 1: Domain schedules + goal modes

**Files:**
- Modify: `lib/domain/enums.dart` — append `intervalDays`, `monthlyDays`; add `GoalMode`
- Modify: `lib/domain/habit_schedule.dart` — fields `intervalDays` (default 1), `monthDays` (default []), `endDate` (date-only), `anchorDate`; `isDueOn` honours end date, interval modulo anchor, month days
- Modify: `lib/domain/schedule.dart` — `scheduleFromFields` gains optional `intervalDays`, `monthDays`, `endDate`, `anchorDate`
- Modify: `lib/domain/streak_engine.dart` — `dayMeetsGoal(..., {GoalMode goalMode})`; `replayStreak(..., {GoalMode goalMode})`; day-based loop implicit-clean rule for atMost elapsed due days
- Modify: `lib/domain/habit_score.dart` — `replayHabitScore(..., {GoalMode goalMode})`; same implicit-clean rule in `_scoreDayBased`
- Modify: `lib/domain/insights_engine.dart` — `buildHabitInsight(..., {GoalMode goalMode})` (atMost completion: elapsed due day with no log counts complete; today needs a logged under-limit amount)
- Test: `test/domain/habit_schedule_v11_test.dart`

**Interfaces:**
- Produces: `HabitSchedule.intervalDays/monthDays/endDate/anchorDate`; `scheduleFromFields({..., int? intervalDays, List<int>? monthDays, DateTime? endDate, DateTime? anchorDate})`; `dayMeetsGoal(String, double?, Map<String,double>, {GoalMode goalMode})`; `replayStreak({..., GoalMode goalMode = GoalMode.atLeast})`; `replayHabitScore({..., GoalMode goalMode = GoalMode.atLeast})`; `buildHabitInsight({..., GoalMode goalMode = GoalMode.atLeast})`.

- [x] **Step 1: Write failing tests** — interval due pattern from anchor (incl. before-anchor), monthly due days, end-date exclusivity/inclusivity, atMost `dayMeetsGoal`, streak: elapsed unlogged atMost days keep streak, over-limit day breaks it (manual freeze), today unlogged does not increment; score: implicit-clean gains, over-limit decays.
- [x] **Step 2: Run — FAIL.**
- [x] **Step 3: Implement.**
- [x] **Step 4: Run — PASS.**

### Task 2: Schema v11 + data plumbing

**Files:**
- Modify: `lib/data/db/tables.dart` — Habits gains `intervalDays` (int?), `monthDay` (int?), `endDate` (text `yyyy-MM-dd`?), `goalMode` (intEnum, default 0)
- Modify: `lib/data/db/app_database.dart` — schemaVersion 11; guarded `_migrateToV11` (addColumn when table+column absent, same pattern as v10)
- Modify: `lib/data/repositories/habit_repository.dart` — `create` gains `intervalDays`, `monthDay`, `endDate`, `goalMode` params
- Modify: `lib/data/export/export_service.dart` — `kExportSchemaVersion` 11; v<11 habit rows gain nulls + `goalMode` 0
- Modify: `lib/domain/sync_merge.dart` — habits row keys gain the four fields; merged envelope schemaVersion 11
- Modify every `scheduleFromFields` call site (habit_providers ×3, today_view_model, today_screen, stats_providers ×2, planner_activity, reminder_coordinator, widget_snapshot_controller) to pass the new fields from the habit row; pass `goalMode: habit.goalMode` at every `replayStreak`/`replayHabitScore`/`buildHabitInsight` call site; atMost checked logic in `computeTodayViewModel` and `habitCheckedTodayProvider`
- Regenerate: `dart run build_runner build`
- Update version-pin tests (schemaVersion 10 → 11) exactly as in the v10 bump
- Test: `test/data/schema_v11_test.dart`, `test/data/migration_v11_test.dart` (mirror v10 tests)

**Interfaces:**
- Consumes: Task 1 domain APIs.
- Produces: `Habit.intervalDays/monthDay/endDate/goalMode` columns; repository `create` params of the same names.

- [x] **Step 1: Write failing tests** — create interval habit persists fields; export v11 round-trip; stripped v10 payload imports with defaults; raw v9-shaped DB migrates to 11 with columns present.
- [x] **Step 2: Run — FAIL.** [ ] **Step 3: Implement + regen.** [ ] **Step 4: Run targeted + export/sync/migration suites — PASS.**

### Task 3: Editor UI for new schedules + goal mode

**Files:**
- Modify: `lib/features/habits/habit_editor_sheet.dart` — state `_intervalDays` (default 2), `_monthDay` (default 1), `_endDate`, `_goalMode`; schedule choice labels grow to five; interval/month-day `_CountPicker` steppers (2–30 / 1–28); end-date row with picker + clear; goal-mode `ConnectedChoiceGroup` under the daily-goal field (build kind only); `_save` persists all fields (interval/monthDay/endDate only for their types, goalMode only with a numeric target)
- Modify: `lib/features/habits/widgets/habit_card.dart` — `_scheduleLabel` covers interval/monthly/end-date (exhaustiveness will require it)
- Modify: l10n ARBs — `scheduleInterval`, `scheduleMonthly`, `scheduleEveryDays`, `scheduleMonthDay`, `goalModeAtLeast`, `goalModeAtMost`, `endDate`, `endDateClear`, `noEndDate`
- Test: extend habit editor tests if present (`test/features/habit_editor_test.dart` or equivalent found by grep) — create an every-3-days habit and an at-most measurable habit through the sheet

**Interfaces:**
- Consumes: Task 2 repository params.

- [x] **Step 1: Write failing test(s).** [ ] **Step 2: Run — FAIL.** [ ] **Step 3: Implement.** [ ] **Step 4: Run — PASS.**

### Task 4: Streak-risk + completion-partner insights

**Files:**
- Modify: `lib/domain/insights_engine.dart` — append `computeStreakRisks` (+ `StreakRiskCandidate`/`StreakRisk`) and `completionPartnerLift` (+ result record/class `PartnerLift`)
- Modify: `lib/features/habits/habit_providers.dart` — `habitPartnerProvider` (family<int> → PartnerLift?): best other-habit partner by lift over the last 90 days of mutually due days (min 10 due days, min 5 partner-done days)
- Modify: `lib/features/stats/stats_providers.dart` — `streakRisksProvider`: due-today unchecked habits with streak > 0 whose usual hour is ≥2h past (1h grace = design decision, not in M3)
- Modify: `lib/features/stats/stats_screen.dart` + a small card widget under `lib/features/stats/widgets/streak_risk_card.dart`
- Modify: `lib/features/habits/widgets/habit_insights_card.dart` — optional `partnerName`/`partnerLift` row; detail screen passes them
- Modify: l10n ARBs — `atRiskTitle`, `atRiskBody`, `insightPartner`
- Test: `test/domain/risk_partner_insights_test.dart`; extend insights UI test for the partner row presence

**Interfaces:**
- Produces: `List<StreakRisk> computeStreakRisks({required DateTime now, required List<StreakRiskCandidate> candidates})` where candidate = (habitId, name, currentStreak, usualHour); `PartnerLift? completionPartnerLift({required Set<String> ownDone, required Set<String> partnerDone, required Set<String> dueDays})` with fields `lift` (0–1).

- [x] **Step 1: Write failing tests.** [ ] **Step 2: Run — FAIL.** [ ] **Step 3: Implement.** [ ] **Step 4: Run — PASS.**

### Task 5: Verification sweep + docs

- [x] **Step 1:** `flutter analyze` clean; full format clean; full `flutter test` PASS.
- [x] **Step 2:** Update `CHANGELOG.md`, `README.md` (schedules/goal modes, backup v11), spec Phase 2 note (2b shipped; remaining: stacking, templates/challenges, CSV/Loop import, share card → Phase 2c).

## Self-review notes

- Spec coverage: interval + monthly schedules ✔, at-most goals ✔, end date ✔ (T1–T3); time-of-day insights deepen ✔ and streak-risk ✔ (T4). Correlation is delivered as completion-partner lift (mood-vs-completion is impossible with mood captured only on check-ins — documented limitation, not hidden).
- Review Focus items map to tests in T1 (anchor/end-date/atMost) and T2 (convergence).
