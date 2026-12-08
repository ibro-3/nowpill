# NowPill Phase 1b (Up Next + Swipe + Routine Runner) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Ship Phase 1b of the approved evolution spec — an Up Next hero card on Today, swipe-to-check on due rows, and a guided Routine Runner MVP — all on the existing `MotionTokens` system.

**Architecture:** Pure derivation stays in the view-model layer (`TodayViewModel.upNext`, `computeRunnerSteps`); Today/Habits screens only render. New widgets live beside their feature (`today/widgets/`, `features/runner/`). The runner is a top-level full-screen go_router route so it is not trapped in a shell branch.

**Tech Stack:** Flutter/Dart 3.14, `material_3_expressive` 1.2.3 (pinned), `motor` springs, Riverpod 3 (hand-written where Drift types involved), `flutter gen-l10n` ARBs.

**Spec:** `docs/superpowers/specs/2026-12-08-nowpill-expressive-evolution-design.md` (Phase 1b section), extended by the Approach-A roadmap approved 2026-12-08: local-first/no-account remains a hard constraint; Phases 2–4 (schema v10, automation, audit) are separate future plans.

## Global Constraints

- Local-first only; no account/server; no new dependencies in Phase 1b.
- No schema change in Phase 1b (schema stays v9 until the single Phase 2 jump to v10).
- Motion: only `MotionScope` tokens; geometry via spatial springs, colour/opacity via effects springs. Stagger 60ms capped 180ms is a house design decision, not an M3 value.
- Corners only from `AppShape` scale; cards stay 12dp; heroes `AppShape.heroIncreased` (32dp). `inner = outer − padding` for nested radii.
- ≥48dp targets; container roles are fills only — foregrounds use `on*` roles or `AppSurfaces` helpers. Emphasized type only for selection/actions/headlines.
- Animations must keep semantics available from frame 0 (`alwaysIncludeSemantics` pattern); reduced motion renders the child directly.
- New l10n keys: EN + ES complete with `@key` descriptions; PT/AR translated for the same short labels (CI ARB-parity must stay green). Run `flutter gen-l10n`.
- Do not revert the pre-existing dirty edits in `lib/features/today/today_screen.dart` (Today-pill removal) or `test/widget_test.dart`; Phase 1b builds on top of them.
- Gates per task: `flutter analyze`, `dart format --set-exit-if-changed` on touched files, targeted tests; full `flutter test` at the end.

## Review Focus

- Past-day view: Up Next must not claim "next" for a past selected day — gate it to the real today; backfill keeps using the tiles.
- Measurable habits: swipe and Runner "Done" must complete the numeric goal, not write a bare check-in that the streak engine treats as full anyway but the amount bar hides.
- Accidental swipe: a partial drag that springs back must not check in; only a committed dismiss confirms.
- Runner with everything already done/skipped, an empty routine, or a routine deleted mid-run: calm empty/finish states, never a crash or a stuck spinner.
- Rapid Up Next changes (check one habit, next springs in): entrance keyed by habit id so it neither replays on rebuild nor hides controls from semantics.

---

### Task 1: Up Next derivation + card

**Files:**
- Create: `lib/features/today/widgets/up_next_card.dart`
- Modify: `lib/features/today/today_view_model.dart` (add `TodayHabit? get upNext` = first unchecked habit, else null)
- Modify: `lib/features/today/today_screen.dart` (insert card after the header, only when viewing the real today and `vm.upNext != null`; keyed `ValueKey('up-next-<id>')`, wrapped in `SpringEntrance`)
- Modify: `lib/l10n/app_en.arb`, `app_es.arb`, `app_pt.arb`, `app_ar.arb` (`upNext`, `upNextReminder`)
- Test: `test/features/today_up_next_test.dart`

**Interfaces:**
- Consumes: `TodayViewModel.habits` (unchecked-first ordering), `CheckPill`, `MorphingShape`, `AppSurfaces.tint/accentBorder`, `AppShape.heroIncreased`, habit `reminderTime` (local time-of-day via `AppFormat.timeOfDay` minutes) and `habitStreakProvider` badge pattern from `_TodayHabitTile`.
- Produces: `TodayViewModel.upNext`; `UpNextCard extends StatelessWidget` with fields `item: TodayHabit`, `onToggle: VoidCallback`, `onTap: VoidCallback`, `onRunRoutine: VoidCallback?`, `runRoutineLabel: String?`. Card tap opens habit detail; CheckPill toggles; optional tonal run-routine button (Task 3 fills it).

- [x] **Step 1: Write failing tests** — seed two due habits: Up Next card shows the first habit only; checking it advances Up Next to the second; viewing a past day (select yesterday via `selectedDayProvider`) hides the card; all-done hides the card.
- [x] **Step 2: Run** `flutter test test/features/today_up_next_test.dart` — expect FAIL (no `upNextCard` key / no `upNext` getter).
- [x] **Step 3: Implement** getter, card (32dp hero container, tint wash, cookie morph icon, emphasized habit name, reminder/streak subtitle, large CheckPill), Today insertion gated on `isViewingTodayProvider`, l10n keys in all four ARBs, `flutter gen-l10n`.
- [x] **Step 4: Run** targeted tests + `test/features/today_screen_test.dart` — expect PASS.

### Task 2: Swipe-to-check on Today rows

**Files:**
- Modify: `lib/features/today/today_screen.dart` (wrap each due-habit tile in a `Dismissible`)
- Test: extend `test/features/today_up_next_test.dart`

**Interfaces:**
- Consumes: Task 1 card stays untouched; tile callbacks `onToggle` (classic) / `onCompleteGoal` (measurable).
- Produces: unchecked rows swipe `startToEnd` (directional, RTL-safe) to check in / complete goal. `confirmDismiss` runs the callback and returns `false` (the row stays; the view model re-sorts it to done). Checked rows and quit rows are not dismissible.

- [x] **Step 1: Write failing test** — drag the first habits row far start-to-end: habit becomes checked (ring advances, repo has today's check-in). Drag a checked row: stays checked, nothing changes.
- [x] **Step 2: Run** — expect FAIL (no dismissible).
- [x] **Step 3: Implement** `Dismissible` with directional background (habit-color wash + check icon), `confirmDismiss` → callback + `false`, key `ValueKey('today-swipe-<id>')`.
- [x] **Step 4: Run** targeted + today tests — expect PASS.

### Task 3: Routine Runner MVP

**Files:**
- Create: `lib/features/runner/runner_steps.dart` (`computeRunnerSteps`)
- Create: `lib/features/runner/routine_runner_screen.dart`
- Modify: `lib/core/router/app_router.dart` (top-level route `/runner/:routineId`, name `routineRunner`)
- Modify: `lib/features/today/today_screen.dart` (Up Next card gets `onRunRoutine` when the up-next habit's routine has ≥2 remaining due habits; label from `allRoutinesProvider`)
- Modify: l10n ARBs (`runnerTitle`, `runnerStepOf`, `runnerDone`, `runnerSkip`, `runnerFinish`, `runnerEmpty`, `runnerBackToToday`, `runRoutine`)
- Test: `test/features/runner_steps_test.dart`, `test/features/routine_runner_test.dart`

**Interfaces:**
- Consumes: `todayViewModelProvider` (due habits for the selected day), `habitRepositoryProvider.checkIn` (measurable: `amount: targetAmount`), `SpringSwitcher`, `SpringWavyProgressBar`, `CheckPill`.
- Produces: `List<TodayHabit> computeRunnerSteps({required List<TodayHabit> habits, required int routineId})` — unchecked habits only, filtered by `habit.routineId == routineId` (`-1` = Unrouted), order preserved. `RoutineRunnerScreen({required int routineId})` — one habit at a time; Done writes the check-in and advances; Skip advances without writing; progress bar = resolved/total; finish state when all steps resolved; empty state when no steps.

- [x] **Step 1: Write failing tests** — pure: filtering by routine id, unrouted `-1`, checked excluded, order preserved. Widget: seed a 2-habit routine, open runner route, Done on step 1 advances to step 2 and writes the check-in; Skip advances without writing; finishing shows the finish state; empty routine shows empty state.
- [x] **Step 2: Run** — expect FAIL (symbols missing).
- [x] **Step 3: Implement** steps fn, screen (big morphing icon card, emphasized name, streak badge, Done/Skip buttons ≥48dp, `SpringSwitcher` keyed by habit id per step, wavy progress), route, Up Next entry wiring, l10n.
- [x] **Step 4: Run** targeted tests — expect PASS.

### Task 4: Verification sweep + docs

- [x] **Step 1:** `flutter analyze` — clean. `dart format --output=none --set-exit-if-changed lib test` — clean on touched files.
- [x] **Step 2:** full `flutter test` — PASS.
- [x] **Step 3:** 320dp / 2× text / RTL spot-check via existing harnesses for the new card and runner (add one bounded widget test at textScaler 2.0 if none covers them).
- [x] **Step 4:** Update `CHANGELOG.md` Unreleased + `README.md` feature bullets. Note deferred item in the spec: card→detail container transform (Hero) deferred pending on-device flight check; Phases 2–4 remain separate plans.

## Self-review notes

- Spec coverage: Up Next ✔ (T1), swipe-to-check ✔ (T2), Routine Runner MVP ✔ (T3), container transform — explicitly deferred with reason (T4 docs), timer habits remain Phase 3 per spec.
- Review Focus items map to tests: past-day gating (T1), measurable completion (T2/T3), partial-drag no-op (T2 drag test asserts state after a short drag), empty/finish runner (T3), keyed entrance (T1).
