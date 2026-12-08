# NowPill Expressive Phase 1 (Score + Grid View) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Ship the Habit Score engine and a List/Grid view toggle on the Habits tab (Option A, Phase 1 of the spec).

**Architecture:** Pure-Dart score replay in `lib/domain/habit_score.dart` mirroring `streak_engine.dart`; a hand-written Riverpod family provider exposes it per habit; the Habits screen gains a session-only view-mode notifier and renders existing `YearHeatmap` rows in Grid mode, each row spring-entranced via the existing `SpringEntrance`.

**Tech Stack:** Flutter/Dart 3.14, `material_3_expressive` 1.2.3 (pinned), `motor` springs, Riverpod 3 (hand-written where Drift types involved), `flutter gen-l10n` ARBs.

**Spec:** `docs/superpowers/specs/2026-12-08-nowpill-expressive-evolution-design.md`

## Global Constraints

- Local-first only; no account/server; no new dependencies in Phase 1.
- Domain code: no Flutter imports; reuse `dayMeetsGoal`, `daysBetween`, `formatDate`, `nextDay` from `streak_engine.dart`/`date_utils.dart`.
- Motion: only `MotionScope` tokens; opacity/colour via effects springs, geometry via spatial. Stagger 60ms capped 180ms is a house design decision, not an M3 value.
- Corners only from `AppShape` scale; cards stay 12dp; heroes 32dp.
- New l10n keys: EN + ES complete with `@key` descriptions; PT/AR core labels allowed per existing scaffold policy; `flutter gen-l10n` must be clean.
- Do not touch pre-existing dirty files `lib/features/today/today_screen.dart`, `test/widget_test.dart`.
- Gates per task: `flutter analyze`, `dart format --set-exit-if-changed` on touched files, targeted tests, then full `flutter test` at the end.

## Review Focus

- DST/week boundaries: score replay must use `daysBetween` (UTC date-only) like the streak engine, giving identical results across DST transitions.
- Today-not-yet-checked must never decay score (midnight checks would feel broken).
- Paused/frozen days must be score-neutral, matching streak semantics, or vacation would punish users.
- Weekly-target habits must not decay on individual off-days.
- Grid mode on a 320dp window at 2× text must not overflow; year heatmap cells already shrink to fit width.
- Quit habits: a relapse decays but a clean streak must rebuild score; pauses stay neutral.

---

### Task 1: Habit Score domain engine

**Files:**
- Create: `lib/domain/habit_score.dart`
- Test: `test/domain/habit_score_test.dart`

**Interfaces:**
- Consumes: `HabitSchedule.isDueOn/isDayBased`, `dayMeetsGoal(String, double?, Map<String,double>)`, `formatDate`, `parseDate`, `nextDay`, `daysBetween`, `startOfWeek` (existing).
- Produces: `class HabitScoreResult { final double score; final int scoredDays; final int completedDays; }`, `const scoreCompletionGain = 0.22`, `const scoreMissDecay = 0.82`, `const scoreWeekGain = 0.35`, `const scoreWeekMissDecay = 0.75`, `const scoreRelapseDecay = 0.45`, and `HabitScoreResult replayHabitScore({required HabitSchedule schedule, required Set<String> checkins, required DateTime today, required DateTime startDate, double? targetAmount, Map<String,double> amounts = const {}, Set<String> pausedDates = const {}, Set<String> frozenDates = const {}, HabitKind kind = HabitKind.build, Set<String> relapses = const {}})`.

- [x] **Step 1: Write the failing tests** — empty history → 0; 7 consecutive daily completions → score in (75, 90) and `completedDays == 7`; today unchecked after 6 completions → score unchanged vs. yesterday's replay; one fully-elapsed miss multiplies by `scoreMissDecay` (±0.01); paused and frozen missed days are neutral; weekly-target met week gains, elapsed unmet week decays, current unmet week neutral, individual off-days do not decay; quit clean days gain and a relapse multiplies by `scoreRelapseDecay`; backfill of the missed day restores the higher score (replay purity).
- [x] **Step 2: Run** `flutter test test/domain/habit_score_test.dart` — expect compile failure (file missing).
- [x] **Step 3: Implement** `replayHabitScore` in `lib/domain/habit_score.dart`: day-based loop from start to today (goal-met → toward-100 gain; elapsed scheduled miss, not today/paused/frozen → ×0.82; else neutral); weekly-target loop over Monday weeks (met → toward-100 gain; elapsed unmet and not fully paused → ×0.75); quit loop (relapse → ×0.45, clean & not paused → gain). Clamp 0–100.
- [x] **Step 4: Run** the test file — expect PASS. Run `flutter test test/domain/streak_engine_test.dart` — expect PASS (no shared-code regressions).
- [x] **Step 5: Commit** `feat(domain): add replayed habit score engine`.

### Task 2: Score provider + view-mode state

**Files:**
- Modify: `lib/features/habits/habit_providers.dart`
- Test: `test/features/habit_score_provider_test.dart` (only if a lightweight harness exists; otherwise covered by Task 4 widget test)

**Interfaces:**
- Consumes: Task 1 `replayHabitScore`; existing `habitProvider`, `habitCheckinsProvider`, `habitStreakProvider` (for frozenDates), `pausedDaysProvider`, `scheduleFromFields`.
- Produces: `enum HabitsViewMode { list, grid }`, `HabitsViewModeNotifier extends Notifier<HabitsViewMode>` + `habitsViewModeProvider = NotifierProvider<...>(...)` (session-only, default `list`), and `habitScoreProvider = Provider.family<HabitScoreResult, int>`.

- [x] **Step 1: Write failing test** where harness permits: seed an in-memory repo habit + checkins, expect `habitScoreProvider(id).score > 0` after completions and `habitsViewModeProvider` defaults to `list`.
- [x] **Step 2: Run** — expect failure (symbols missing).
- [x] **Step 3: Implement** both providers hand-written (no codegen; Drift workaround per `doc/m3e_spike_decision.md`). Score provider passes streak `frozenDates` through so frozen days stay neutral.
- [x] **Step 4: Run** targeted tests + `flutter analyze` — expect PASS.
- [x] **Step 5: Commit** `feat(habits): expose habit score and view-mode state`.

### Task 3: l10n strings

**Files:**
- Modify: `lib/l10n/app_en.arb`, `lib/l10n/app_es.arb`, `lib/l10n/app_pt.arb`, `lib/l10n/app_ar.arb`

**Interfaces:**
- Produces: `habitsViewList`, `habitsViewGrid`, `habitScore`, `a11yHabitScore(int score)` (ICU plural-free positional), each with `@key` description in EN.

- [x] **Step 1:** Add keys to EN (with descriptions) and ES (translated); PT/AR get the same keys translated core labels only if scaffold policy allows — otherwise English fallback is *not* allowed by CI parity, so add PT/AR translations for these four short labels.
- [x] **Step 2: Run** `flutter gen-l10n` and the l10n parity tests (`flutter test test/l10n` or the ARB parity test found by grep) — expect PASS.
- [x] **Step 3: Commit** `feat(l10n): strings for habit score and grid view`.

### Task 4: Grid view on the Habits tab

**Files:**
- Create: `lib/features/habits/widgets/habit_grid_row.dart`
- Modify: `lib/features/habits/habits_screen.dart`
- Test: `test/features/habits_grid_view_test.dart`

**Interfaces:**
- Consumes: `YearHeatmap` (existing widget: checkins, streak, schedule, startDate, color, onToggleDay, targetAmount, amounts, kind, relapses, pausedDates), `habitScoreProvider`, `habitsViewModeProvider`, `ConnectedChoiceGroup<HabitsViewMode>`, `SpringEntrance(index:)`.
- Produces: `HabitGridRow extends ConsumerWidget` (name + trailing streak/score meta + `YearHeatmap`, tap → detail via callback) and the app-bar/sheet toggle wired into `HabitsScreen` so `SpringSwitcher` key includes the view mode.

- [x] **Step 1: Write failing widget test** — pump Habits screen in grid mode with one seeded habit; expect habit name, a score label matching `habitScore`, and tap opens detail; expect list mode default unchanged.
- [x] **Step 2: Run** — expect failure (widget/provider missing).
- [x] **Step 3: Implement** `HabitGridRow` (filled card, 12dp, name baseline title, score emphasized only as selection-adjacent meta per spec — baseline label is safer: use baseline `labelLarge` + odometer-style number; heatmap below), then wire the toggle above the routine chips and swap list/grid bodies inside the existing `SpringSwitcher`. Grid rows use the same routine grouping headers as list mode. Selecting/bulk behaviour stays list-only (grid rows are tap-to-detail).
- [x] **Step 4: Run** widget test + existing habits tests (`flutter test test/features/habits*`) — expect PASS; add goldens only if harness exists.
- [x] **Step 5: Commit** `feat(habits): add grid view with year heatmaps and scores`.

### Task 5: Verification sweep

- [x] **Step 1:** `flutter analyze` — clean.
- [x] **Step 2:** `dart format --output=none --set-exit-if-changed lib test` — clean (excluding the two pre-existing dirty files if they fail independently; report rather than fix).
- [x] **Step 3:** `flutter test` — full suite PASS.
- [x] **Step 4:** Manual widget checks at 320dp / 2× text / RTL via existing regression harnesses if present; otherwise add one bounded widget test for the grid row at textScaler 2.0.
- [x] **Step 5:** Update `CHANGELOG.md` Unreleased entry + `README.md` feature bullet; commit docs.

## Self-review notes

- Spec coverage: Score ✔ (T1–T2), Grid view ✔ (T4), l10n ✔ (T3), Timeline/Runner/Up-Next are Phase 1b in the spec and deliberately out of this plan. Schema v10 items are Phase 2.
- Review Focus items map to tests: DST/today/paused/frozen/weekly/quit in T1; overflow in T4/T5.
