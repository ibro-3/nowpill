> **Status: superseded** by `docs/superpowers/specs/2026-12-08-nowpill-expressive-evolution-design.md`. Kept for history.

# Complete M3 Expressive Habit Tracker — Competitor-Inspired Upgrade Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship the competitor-inspired P0 upgrade on top of NowPill v0.16 — habit-strength score (Loop), interval + monthly schedules (Loop/HabitKit), time-of-day Today sections and habit-stacking reminders (Habitify), tile strips with partial shading and a shareable year card (HabitKit), explicit Skip (Way of Life), and richer templates (Strides) — while verifying the existing complete tracker against the M3 Expressive motion, shape, type, color, and responsive-layout references. P1 ideas (Health auto-log, Target pace tracker, timer habits, routine runner) are listed as gated follow-up plans in Task 12, not implemented here.

**Architecture:** Local-first Flutter app, unchanged layering: pure-Dart domain engines (`lib/domain`, no Flutter imports) derive all streak/token/strength state by replaying check-in history; Drift/SQLite (`lib/data/db`, schema v9 → v10) stores raw rows only; Riverpod providers expose streams; features (`lib/features/*`) render. All motion reads central `MotionTokens` via `MotionScope.of(context)` (Motor springs bridged from M3 tokens — native Flutter motion physics is unavailable per M3 `platforms.md`); all layout decisions read parent `BoxConstraints` via `LayoutBuilder`.

**Tech Stack:** Flutter / Dart 3.14 (`sdk: ^3.14.0`), `material_3_expressive 1.2.3` (pinned), `motor ^1.1.0`, `material_new_shapes ^1.0.0`, `dynamic_color ^2.1.0`, `flutter_riverpod ^3.5.0`, `go_router ^18.1.4`, `drift ^2.35.4` + `sqlite3 ^3.9.1`, `fl_chart ^1.3.1`, `flutter_local_notifications ^23.0.3`, `share_plus ^13.3.1`, Nunito variable font.

**Spec:** This file, §Background and §Competitor synthesis (self-contained; no separate design doc was written — the approved scope is the P0 tranche decided in conversation on 2026-12-07). Executors read the whole plan before starting.

## Background — what already exists (v0.16, do not rebuild)

NowPill v0.16.0 already implements: Today dashboard with spring progress ring; build + quit habits; daily/weekday/weekly-target schedules; measurable habits (100% counts toward streak); freeze tokens (auto-consume + manual placement, earned by replay, refunded on backfill); routines; scoped vacations (neutral paused days); month + 53×7 year heatmaps with per-day semantics; streak/token widgets; stats (30/90-day trend, weekly bars/review, leaderboard, insights); reminders with notification Done/Snooze; home-screen widgets; folder sync (LWW + tombstones, no server); versioned backup (export schema v9, imports v1–v9); onboarding; search; week planner; app lock + screenshot privacy; EN/ES/PT/AR l10n; M3E adaptive shell (nav bar ↔ rail), `AppTwoPane`, `AppContentPane` (960 dp cap), `AppResponsiveList`; token-clean motion (`AppMotion`/`MotionScope`, no ad-hoc curves — audited in `doc/motion_audit.md`).

**This plan therefore has two kinds of work:** (1) verification tasks that prove the existing core against the references, and (2) the P0 competitor additions in Tasks 2–11. Anything already built is verified, not rewritten.

## Competitor synthesis (patterns only — no copied assets, names, or code)

| Source app | Pattern taken | Used in |
|---|---|---|
| Loop Habit Tracker | Habit-strength score via exponential smoothing; forgiving of a single miss; every-N-days / Nx-per-month schedules; score recomputes when schedule/target edited | Tasks 3, 6 |
| HabitKit / everyday | Tile-grid hero visual; partial-progress shading at 20/40/60/80%; distinct "free day" marker; shareable year-in-review PNG | Tasks 5, 8 |
| Habitify | Time-of-day blocks with auto-switching Today filter; habit-stacking reminders ("when X done, remind Y"); morning/evening briefings | Tasks 4, 7 |
| Way of Life | Explicit Skip as a first-class neutral day state | Task 4 |
| Strides | Rich starter templates; success-rate beside streak (already have); Target/Average tracker types → **deferred P1**, Task 12 | Task 8 (templates only) |
| Streaks | One-tap everywhere (have); Health auto-log, timed tasks → **deferred P1**, Task 12 | — |
| Finch | Gentle tone, earnable streak repairs (≈ our freeze tokens), tutorial quests → onboarding checklist framing in Task 8 | Task 8 |
| Habitica | Floating reward juice → floating score label (Task 6). **Punishment economy, parties, accounts: deliberately rejected** (burnout evidence; conflicts with local-first model) | Task 6 |
| Fabulous / Routinery | Guided routine runner → **deferred P1**, Task 12 | — |

Deliberately not borrowed: habit caps and paywalls, social parties/cloud accounts, punishment mechanics, a virtual-pet companion (would create a second hero moment and an asset pipeline), and Tasks (v0.16 deliberately went habit-only).

## Global Constraints

Every task implicitly includes this section. Values are copied from the M3 references (`tokens.md`, `motion.md`, `layout.md`, `color.md`, `typography.md`, component references) or from `pubspec.yaml`; where a value is a local decision, it is labelled **(local decision)** — M3 publishes no value for it.

- **Motion scheme:** Expressive by default. Spatial springs (geometry: position/size/rotation/corner) overshoot; effects springs (color/opacity) are damping 1.0 and **never** overshoot. Spatial and effects never share a controller.
- **Expressive spring tokens (exact):** spatial fast damping 0.6 / stiffness 800 · spatial default 0.8 / 380 · spatial slow 0.8 / 200 · effects fast 1.0 / 3800 · effects default 1.0 / 1600 · effects slow 1.0 / 800.
- **Standard (reduced-motion) tokens (exact):** spatial 0.9 / 1400, 700, 300 · effects identical to expressive effects.
- **Reduced motion** = user preference OR `MediaQuery.disableAnimations`, OR-ed in `MotionScope` (`lib/core/motion/motion_scheme_provider.dart`). Looping/particle effects short-circuit on `tokens.reduced`. (Local decision: M3 publishes no reduce-motion scheme-swap rule.)
- **No ad-hoc animation** in feature code: no `Curves.*`, `Tween`, fixed-duration implicit animations, or hand-authored `AnimationController` curves outside `lib/core/motion/`. Every animated widget retargets its spring in `build` (`_controller.motion = tokens.…`) so scheme switches and rapid taps redirect in-flight.
- **Hero budget (M3):** one or two hero moments per product. NowPill keeps exactly **one** — the all-done celebration. No task may add a second without amending this plan.
- **Corner radius scale (exact, 10 steps):** 0 / 4 / 8 / 12 / 16 / 20 / 28 / 32 / 48 / full. Cards = 12 dp (`AppShape.card`); hero surfaces 28/32 dp; sheets 28 dp top. Nested radius: `inner = outer − padding` (`AppShape.inner`) — never reuse the parent radius.
- **Breakpoints (exact):** compact <600, medium 600–839, expanded 840–1199, large 1200–1599, extra-large ≥1600 dp. Margins 16 dp compact / 24 dp otherwise; pane spacer 24 dp; fixed-pane defaults 360 dp (expanded) / 412 dp (large+). (`AppBreakpoints` already mirrors these.)
- **Layout decisions** come from parent `BoxConstraints` (`LayoutBuilder`) or window size (`MediaQuery.sizeOf`) — never `MediaQuery.orientationOf`, `OrientationBuilder`, or device-type checks. Do not lock orientation. Lazy lists only (`ListView.builder`/`separated`, `GridView.builder`).
- **Type:** emphasized styles swap weight only (same size/line-height) and are reserved for selection, actions, headlines, editorial. Button labels = `label large` baseline (14sp/20sp/0.1sp, Medium); emphasized `label large` is Bold. Do not change type *sizes* when customizing; NowPill's heavier Nunito weights are a documented local decision.
- **Color:** body region `surface`, navigation region `surface container` at **every** breakpoint. Container roles are fills only; text/icons use paired `on *` roles. Dividers and card outlines use `outline variant`; `outline` only for real boundaries. Contrast floors: **3:1** large text/graphics, **4.5:1** small text. Per-habit colors are fills paired via `AppSurfaces.onAccent`/`graphic`/`fill` (0.18 luminance threshold is a local decision).
- **Targets:** minimum 48×48 dp for every interactive element, including chips and icon buttons whose visuals are smaller (wrap with the existing hit-area pattern).
- **Data:** streaks, tokens, and the new strength score are **derived by replay** — never stored counters. `HabitScheduleType`/`HabitKind`/`FreezeMode` are stored as ints: **append new enum values only, never reorder**. Local-first: no accounts, ads, analytics, or habit-count caps.
- **Dependencies are pinned:** do not bump `material_3_expressive 1.2.3` or add dependencies in this plan without a spike note in `doc/m3e_spike_decision.md`.

## Review Focus

The five input classes most likely to bite a person using this software, most likely first. Each is pinned by a test in the owning task.

1. **Clock/DST/locale week-start shifts** move due days for interval/monthly schedules; a reasonable person expects yesterday's streak to survive a timezone flight and a Sunday-vs-Monday week start. → Task 1 tests (DST spring-forward day, week-start independence).
2. **Migration v9→v10 and folder-sync merge remapping** new `HabitSkips` rows and stacking references across devices; a reasonable person expects backup→restore and two-device sync to preserve every skip and reminder chain. → Tasks 2, 11 tests.
3. **Rapid check/undo/skip taps** race springs against the `unique(habitId, date)` constraint; a reasonable person expects the final DB state to match the last tap, with no stacked tickers or crashes. → Tasks 4, 6 tests (extend `test/features/motion_interrupt_test.dart` patterns).
4. **320 dp width at 2× text scale in RTL** overflows new tile strips, time-block sections, and editor steppers; a reasonable person expects every control reachable and untruncated. → Tasks 4, 5, 9, 10 tests.
5. **Day-state conflation:** skip vs freeze vs paused (vacation) vs unscheduled must stay distinct in streak replay, heatmaps, strength, and reminders; a reasonable person expects a Skip to cost no token and break nothing. → Tasks 1–5 tests.

## File structure

**Create:**
- `lib/domain/habit_strength_engine.dart` — derived strength score + series (Loop-inspired, clean-room math)
- `lib/domain/time_blocks.dart` — pure time-of-day block resolution
- `lib/domain/habit_templates.dart` — starter template catalogue
- `lib/core/widgets/habit_tile_strip.dart` — last-35-days card strip with partial shading
- `lib/core/widgets/floating_score_label.dart` — rise+fade "+1" label on check-in
- `lib/data/export/share_card_service.dart` — year-in-review PNG rendering via `share_plus`
- Tests: `test/domain/interval_schedule_test.dart`, `test/domain/monthly_target_test.dart`, `test/domain/habit_strength_test.dart`, `test/domain/time_blocks_test.dart`, `test/domain/habit_templates_test.dart`, `test/data/schema_v10_migration_test.dart`, `test/features/today_time_blocks_test.dart`, `test/features/habit_tile_strip_test.dart`, `test/features/share_card_test.dart`, `test/features/rail_threshold_test.dart`

**Modify:**
- `lib/domain/enums.dart` — append `everyNDays`, `monthlyTarget` to `HabitScheduleType`
- `lib/domain/habit_schedule.dart`, `lib/domain/schedule.dart` — new fields/constructors, anchored `isDueOn`
- `lib/domain/streak_engine.dart` — interval due-logic via anchor, monthly-period replay, skips as neutral days
- `lib/domain/heatmap.dart` — `skipped` state; free-day rendering inputs
- `lib/domain/reminder_planner.dart` — stacked-reminder planning, anchored due checks
- `lib/domain/insights_engine.dart` — surface strength in insights (Task 6)
- `lib/data/db/tables.dart` — `HabitSkips` table; habit columns `intervalDays`, `targetPerMonth`, `stackAfterHabitId`, `stackDelayMinutes`; routine columns `startMinute`, `endMinute`
- `lib/data/db/app_database.dart` — schemaVersion 10 + migration
- `lib/data/db/daos/habits_dao.dart`, `lib/data/repositories/habit_repository.dart` — new fields, `skipHabitDay`/`unskipHabitDay`
- `lib/data/export/export_service.dart` — `kExportSchemaVersion = 10`, import v1–v10 with defaults
- `lib/data/sync/*` — register new table/fields in envelopes and merge
- `lib/data/notifications/reminder_coordinator.dart` — fire stacked reminders on check-in; briefings
- `lib/core/settings/app_settings.dart` — `briefingMorningMinute`, `briefingEveningMinute`
- `lib/features/today/today_view_model.dart`, `today_screen.dart` — time-block sections, Skip action
- `lib/features/habits/widgets/habit_card.dart` — tile strip slot
- `lib/features/habits/habit_detail_screen.dart`, `habit_editor_sheet.dart` — strength card, new schedule options, share action
- `lib/features/habits/widgets/habit_heatmap.dart`, `year_heatmap.dart`, `heatmap_semantics.dart` — skipped state + semantics
- `lib/features/onboarding/onboarding_screen.dart` — template picker
- `lib/features/settings/settings_screen.dart` — briefing times, time-block ranges on routines
- `lib/features/shell/app_shell.dart` — expanded-rail threshold reconciliation (Task 10)
- `lib/l10n/app_en.arb` (+ es/pt/ar per existing scaffold convention), `lib/core/motion/*` (only if a new primitive is unavoidable — prefer existing `SpringEntrance`/`SpringSwitcher`/`SpringPress`)

---

### Task 1: Baseline verification of the existing complete tracker

**Files:**
- Test: `test/core/plan_baseline_test.dart` (create)

**Interfaces:**
- Consumes: existing `replayStreak` (`lib/domain/streak_engine.dart:109`), `AppBreakpoints.ofWidth` (`lib/core/layout/app_breakpoints.dart:44`), `MotionTokens.expressive/standard` (`lib/core/motion/app_motion.dart:130,142`)
- Produces: a green baseline suite proving current behavior before any schema change; later tasks may not break these tests except by superseding them explicitly.

- [ ] **Step 1: Write the baseline test**

```dart
testWidgets('baseline: rail replaces bar at the exact M3 boundary', (tester) async {
  // Pump AppShell in a 599dp-wide window -> navigation bar present.
  // Pump AppShell in a 600dp-wide window -> navigation rail present.
  // (Record current behavior verbatim; Task 10 changes the *expanded*
  // threshold, not this bar/rail boundary.)
});

test('baseline: expressive spatial fast is damping 0.6 / stiffness 800', () {
  // Assert via MotionTokens.expressive.spatialFast describe/params exposed
  // by motor; if params are not inspectable, assert token identity with
  // AppMotion.expressiveSpatialFast instead.
});
```

- [ ] **Step 2: Run to verify it passes on v0.16** (baseline must be green before changes)

Run: `flutter test test/core/plan_baseline_test.dart`
Expected: PASS

- [ ] **Step 3: Run the full existing gates and record results in `doc/motion_audit.md` (new dated section)**

Run: `flutter analyze && flutter test`
Expected: analyze clean; full suite green (563 tests at v0.16 per `doc/motion_audit.md` — update the count).

- [ ] **Step 4: Grep audits (must stay true after every later task)**

Run: `grep -rn "Curves\.\|OrientationBuilder\|orientationOf" lib --include=*.dart`
Expected: no matches in feature code (core primitives in `lib/core/motion/` are the only allowed animation-controller site).

- [ ] **Step 5: Commit**

```bash
git add test/core/plan_baseline_test.dart doc/motion_audit.md
git commit -m "test: baseline suite for competitor-upgrade plan"
```

---

### Task 2: Schema v10 — interval/monthly fields, skips, stacking, time blocks

**Files:**
- Modify: `lib/data/db/tables.dart`, `lib/data/db/app_database.dart`, `lib/data/db/daos/habits_dao.dart`, `lib/data/repositories/habit_repository.dart`, `lib/data/export/export_service.dart`
- Create: `test/data/schema_v10_migration_test.dart`
- Test: `test/data/backup_roundtrip_v10_test.dart` (create; follow existing backup test patterns if present, else model on `export_service` tests)

**Interfaces:**
- Consumes: schema v9 (`AppDatabase.schemaVersion == 9`, `app_database.dart:46`); `kExportSchemaVersion = 9` (`export_service.dart:33`)
- Produces:
  - `Habits.intervalDays` (`IntColumn`, nullable), `Habits.targetPerMonth` (`IntColumn`, nullable), `Habits.stackAfterHabitId` (`IntColumn`, nullable), `Habits.stackDelayMinutes` (`IntColumn`, nullable, default 0)
  - `Routines.startMinute` / `Routines.endMinute` (`IntColumn`, nullable; minutes since midnight; null = unblocked)
  - New table `HabitSkips` exactly mirroring `HabitFreezes` shape: `id`, `uuid` (unique, `syncUuid.v4`), `updatedAt` (UTC millis), `habitId` FK cascade, `habitUuid`, `date` (`yyyy-MM-dd`), `createdAt`; `uniqueKeys => [{habitId, date}]`
  - `HabitRepository.skipHabitDay(int habitId, String date) -> Future<void>` (idempotent insert), `unskipHabitDay(int habitId, String date) -> Future<void>`, `watchSkips(int habitId) -> Stream<List<HabitSkip>>`, `watchAllSkips()`
  - `kExportSchemaVersion = 10`; import accepts 1–10, missing new fields default to null/empty

- [ ] **Step 1: Write the failing migration test**

```dart
test('v9 -> v10 preserves habits and adds skips/time-block columns', () async {
  // Open a v9 in-memory DB fixture with one habit + one checkin,
  // migrate to 10, assert: habit row intact, intervalDays/targetPerMonth/
  // stackAfterHabitId == null, routines.startMinute == null,
  // habit_skips table exists and is empty.
});
```

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/data/schema_v10_migration_test.dart`
Expected: FAIL (schemaVersion is 9)

- [ ] **Step 3: Implement migration**

In `tables.dart` add the columns/table above. In `app_database.dart`: bump `schemaVersion` to 10, add `if (from < 10) await _migrateToV10(m);` following the `_migrateToV6/_migrateToV7` guard pattern (`_tableExists`/`_columnExists`), update the class doc comment (schema v10 sentence). In `export_service.dart`: bump `kExportSchemaVersion` to 10, decode new fields with null defaults, encode skips. In `habit_repository.dart`/`habits_dao.dart`: add the skip methods mirroring freeze queries; extend `create(...)` with `intervalDays`, `targetPerMonth`, `stackAfterHabitId`, `stackDelayMinutes` named params (all optional, default null/0 — existing callers unchanged).

- [ ] **Step 4: Regenerate Drift code**

Run: `dart run build_runner build`
Expected: `app_database.g.dart` updated, no analyzer errors.

- [ ] **Step 5: Run tests**

Run: `flutter test test/data/schema_v10_migration_test.dart test/data/backup_roundtrip_v10_test.dart && flutter test`
Expected: PASS (full suite still green — this is the migration safety gate)

- [ ] **Step 6: Commit**

```bash
git add lib/data "test/data/schema_v10_migration_test.dart" "test/data/backup_roundtrip_v10_test.dart"
git commit -m "feat(db): schema v10 — interval schedules, skips, stacking, time blocks"
```

---

### Task 3: Domain — interval + monthly schedules and the strength engine

**Files:**
- Modify: `lib/domain/enums.dart`, `lib/domain/habit_schedule.dart`, `lib/domain/schedule.dart`, `lib/domain/streak_engine.dart`, `lib/domain/heatmap.dart`
- Create: `lib/domain/habit_strength_engine.dart`, `test/domain/interval_schedule_test.dart`, `test/domain/monthly_target_test.dart`, `test/domain/habit_strength_test.dart`
- Test: modify `test/domain/schedule_test.dart`, `test/domain/streak_engine_test.dart`, `test/domain/heatmap_test.dart` only by addition

**Interfaces:**
- Consumes: `replayStreak({...})` existing signature (`streak_engine.dart:109-121`) — extended with one new optional param `Set<String> skippedDates = const {}` treated exactly like `pausedDates` for streak purposes (neutral: no miss, no token, no gain; a real check-in that day still counts)
- Produces:
  - `HabitScheduleType.everyNDays` (index 3), `monthlyTarget` (index 4) — appended, never reordered
  - `HabitSchedule({required type, weekdays, targetPerWeek, this.intervalDays, this.targetPerMonth})` with constructors `HabitSchedule.everyNDays(int n)` and `HabitSchedule.monthlyTarget(int n)`; `bool get isDayBased` false for weekly **and** monthly targets
  - `bool isDueOn(DateTime day, {DateTime? anchor})` — **breaking-change care:** every-N-days due = `anchor != null && day.difference(anchor-only-date).inDays % intervalDays == 0` and `day` not before anchor; with `anchor == null` every-N-days returns false (never silently daily). All existing callers that have a habit start date must pass `anchor: startDate` (streak engine, heatmap, `today_view_model.dart:95`, reminder planner via new optional param below)
  - `scheduleFromFields({required type, weekdays, targetPerWeek, intervalDays, targetPerMonth})` — new optional params, defaults preserve current behavior
  - Monthly replay mirrors `_replayWeeklyTarget`: period = calendar month (locale-independent — streaks always ISO, per `app_settings.dart:59` comment), frozen key = first day of month, token earn = 1 per 2 completed months (**local decision**; weekly stays per 4 weeks)
  - Heatmap: new `HeatmapDayState.skipped`; classification order: future/before-start → inactive; quit logic; check-in → done/partial; skipped → `skipped` (before paused check so an explicit skip wins visually); frozen; paused; missed; unscheduled
  - Strength (clean-room, Loop-inspired description only — do not port Loop code): 
    ```dart
    class StrengthResult {
      final double current;                 // 0..100
      final List<({DateTime day, double score})> series; // per scheduled day (day-based) or per period (weekly/monthly), oldest first
    }
    StrengthResult computeHabitStrength({
      required HabitSchedule schedule,
      required Set<String> checkins,
      required DateTime today,
      required DateTime startDate,
      DateTime? anchor,
      double? targetAmount,
      Map<String, double> amounts = const {},
      Set<String> frozenDates = const {},
      Set<String> skippedDates = const {},
      Set<String> pausedDates = const {},
      HabitKind kind = HabitKind.build,
      Set<String> relapses = const {},
    })
    ```
    Algorithm (fixed by this plan; α and frozen observation are **local decisions**, not M3 and not claimed to equal Loop's constants): iterate scheduled days/periods from startDate to today; observation = 1.0 if goal met (`dayMeetsGoal`), else clamp(amount/target, 0, 1) for measurable partials, else 0.0; frozen day observation = 0.5; skipped/paused days are *not* updated (carry previous score, excluded from series); per-period habits use period observation = clamp(completions/target, 0, 1); quit habits observe 1.0 per non-relapse day, 0.0 on relapse. Update: `s += alpha * (obs - s)` with `alpha = 0.08` per scheduled day, `0.35` per week, `0.6` per month. `current = 100 * s`. Because it is derived, editing schedule/target automatically recomputes history (Loop behavior).

- [ ] **Step 1: Write failing domain tests**

```dart
// interval_schedule_test.dart
test('every 3 days anchored Mon: due Mon/Thu/Sun, streak survives off-days', () {
  final s = HabitSchedule.everyNDays(3);
  final anchor = DateTime(2026, 12, 7); // a Monday
  expect(s.isDueOn(DateTime(2026, 12, 7), anchor: anchor), isTrue);
  expect(s.isDueOn(DateTime(2026, 12, 8), anchor: anchor), isFalse);
  expect(s.isDueOn(DateTime(2026, 12, 10), anchor: anchor), isTrue);
  expect(s.isDueOn(DateTime(2026, 12, 10)), isFalse); // no anchor, never silently due
});

// monthly_target_test.dart
test('monthly target 10: streak counts completed months; all-paused month neutral', () { /* ... */ });

// habit_strength_test.dart
test('30 perfect days score > 80; one miss after keeps score > 50 and < previous', () { /* ... */ });
test('skipped and paused days do not change the score series', () { /* ... */ });
test('DST spring-forward day does not shift interval due days', () { /* anchor across 2026-03-29 EU / 2026-03-08 US; due computed on calendar days via date-only difference */ });
```

- [ ] **Step 2: Run to verify failures**

Run: `flutter test test/domain/interval_schedule_test.dart test/domain/monthly_target_test.dart test/domain/habit_strength_test.dart`
Expected: FAIL (compile errors: new constructors/enum values missing)

- [ ] **Step 3: Implement enums + schedule**

Append enum values in `enums.dart` with doc comments matching existing style. Extend `HabitSchedule` (fields above; update class doc). Extend `scheduleFromFields`. Update `isDayBased` and all exhaustive switches on `HabitScheduleType` (`grep -rn "HabitScheduleType\." lib` — fix every site the compiler/analyzer flags; do not add default fallbacks that mask new types).

- [ ] **Step 4: Implement streak replay + heatmap**

In `streak_engine.dart`: pass `anchor: startDate` into due checks; add `skippedDates` param merged with `pausedDates` in **all** replay paths (day-based, weekly, monthly, and quit — document why: neutral semantics identical, distinction is presentational only); add `_replayMonthlyTarget` mirroring `_replayWeeklyTarget` (month iteration via `DateTime(y, m+1, 1)` normalization, `monthsPerToken = 2` const beside `weeksPerToken`). In `heatmap.dart`: add `skipped` state + branch above. Update every widget switch over `HeatmapDayState` (compiler will list them). Then fix every `scheduleFromFields`/`isDueOn` call site (`grep -rn "scheduleFromFields\|isDueOn" lib`) to pass the habit's persisted `intervalDays`/`targetPerMonth` fields and `anchor: habit.createdAt` where a start date exists — at minimum `lib/features/habits/habit_providers.dart`, `lib/features/today/today_view_model.dart`, `lib/domain/insights_engine.dart`, and the widget-snapshot path (which funnels through `computeTodayViewModel`). Finally, wire `skippedDates` data flow: habit providers load `watchSkips(habitId)` dates and pass them into `replayStreak`/`computeHabitStrength`/`heatmapDayState` (new optional params default empty, so tests and widget snapshot update in the same commit).

- [ ] **Step 5: Implement the strength engine** exactly per the Interfaces algorithm (date-only iteration using `date_utils.dart` helpers `formatDate`, `nextDay`, `startOfWeek`; month start via `startOfMonth` if present else `DateTime(y, m, 1)`).

- [ ] **Step 6: Run tests**

Run: `flutter test test/domain/ && flutter test`
Expected: PASS, including all pre-existing streak/heatmap tests unchanged (byte-identical results for old schedule types is an acceptance criterion).

- [ ] **Step 7: Commit**

```bash
git add lib/domain test/domain
git commit -m "feat(domain): interval/monthly schedules, skips, habit-strength engine"
```

---

### Task 4: Today time-of-day blocks + explicit Skip

**Files:**
- Create: `lib/domain/time_blocks.dart`, `test/domain/time_blocks_test.dart`, `test/features/today_time_blocks_test.dart`
- Modify: `lib/features/today/today_view_model.dart`, `lib/features/today/today_screen.dart`, `lib/features/today/today_providers.dart`, `lib/features/settings/settings_screen.dart` (routine editor: block ranges), `lib/features/habits/widgets/habit_card.dart` (Skip menu action via overflow/long-press — reuse existing selection/menu patterns, no new gesture conflicts)
- Modify: `lib/core/settings/app_settings.dart` (briefing fields are Task 7; not here)

**Interfaces:**
- Consumes: Routines with `startMinute`/`endMinute` (Task 2); `computeTodayViewModel` (`today_view_model.dart:69`); `HabitRepository.skipHabitDay/unskipHabitDay` (Task 2)
- Produces:
  - `class TimeBlockDef { final int routineId; final String name; final int startMinute; final int endMinute; }`
  - `TimeBlockDef? timeBlockAt(List<TimeBlockDef> blocks, DateTime now)` — block where `startMinute <= now.hour*60+now.minute < endMinute`; overlapping blocks: earliest `startMinute` wins (documented local decision); null when none matches
  - `TodayViewModel` gains `Map<int, List<TodayHabit>> byRoutine` (routine id → habits; unrouted habits under key `0`, label from l10n "Any time") while keeping flat `habits` list (widget snapshot + existing tests unchanged)
  - Today UI: one section per routine that has due habits, ordered by `startMinute` (unblocked last); section headers use emphasized `titleSmall` (selection/context emphasis per M3 typography); switching sections is *not* navigation — sections stack and scroll; the current block's section auto-expands and others remain visible collapsed-by-header only if content overflows (local decision: keep all sections expanded by default to avoid hiding check-ins)
  - Skip: overflow-menu/long-press action "Skip today" on a due habit card → `skipHabitDay` + undo snackbar (`UndoSnackBar` pattern) → habit leaves due list for that day (neutral, no token). Skipped state is queryable via `watchSkips` merged into today providers' paused set for *display* filtering only — streak impact flows through domain `skippedDates` (Task 3)

- [ ] **Step 1: Write failing tests**

```dart
// time_blocks_test.dart
test('timeBlockAt: 07:30 inside 06:00-10:00 block; 05:59 outside; overlap picks earliest start', () { /* ... */ });
test('null start/end routines never match', () { /* ... */ });

// today_time_blocks_test.dart
testWidgets('Today auto-expands current block section and still lists Any-time habits', (tester) async { /* fixed clock via provider override used by existing today tests */ });
testWidgets('Skip today removes habit from due list and undo restores it', (tester) async { /* ... */ });
testWidgets('320dp RTL: block sections do not overflow at 2x text', (tester) async { /* ... */ });
```

- [ ] **Step 2: Run to verify failures**

Run: `flutter test test/domain/time_blocks_test.dart test/features/today_time_blocks_test.dart`
Expected: FAIL

- [ ] **Step 3: Implement domain + view model**

`time_blocks.dart` pure functions as specified. Extend `computeTodayViewModel` with optional `Set<int> skippedHabitIds = const {}` (habits explicitly skipped for the selected day; default empty so widget-snapshot and existing test callers are unchanged) and `byRoutine` grouping preserving current sort (unchecked first, then `sortOrder`) *within* each section.

- [ ] **Step 4: Implement UI**

Today screen sections + headers; Skip action wired through providers to repository; settings routine editor gains start/end time pickers (nullable, clearable; validation `start < end`, same-day only — no overnight wrap in v1, documented local decision). Motion: new sections enter with existing `SpringEntrance` (`spatialDefault` geometry + `effectsDefault` opacity on separate controllers — do not hand-roll). No lateral slide between sections (they are not peer pages); do not add hero choreography.

- [ ] **Step 5: Run tests**

Run: `flutter test test/features/today_time_blocks_test.dart test/features/today_screen_test.dart test/features/today_measurable_test.dart && flutter test`
Expected: PASS

- [ ] **Step 6: Commit**

```bash
git add lib/domain/time_blocks.dart lib/features test/domain/time_blocks_test.dart test/features/today_time_blocks_test.dart
git commit -m "feat(today): time-of-day blocks and explicit Skip"
```

---

### Task 5: Habit card tile strip with partial shading

**Files:**
- Create: `lib/core/widgets/habit_tile_strip.dart`, `test/features/habit_tile_strip_test.dart`
- Modify: `lib/features/habits/widgets/habit_card.dart`, `lib/features/habits/widgets/heatmap_semantics.dart` (shared day-label helper reuse)

**Interfaces:**
- Consumes: `heatmapDayState(...)` (`heatmap.dart:38`) extended in Task 3; `AppSurfaces.fill` (`app_surfaces.dart:120`) for ≥3:1 fills; measurable fraction `amount/target` per day
- Produces:
  - `HabitTileStrip({required HabitSchedule schedule, required DateTime today, required DateTime startDate, required Set<String> checkins, required Set<String> frozenDates, Map<String, double> amounts = const {}, double? targetAmount, Set<String> skippedDates = const {}, Set<String> pausedDates = const {}, HabitKind kind = HabitKind.build, Set<String> relapses = const {}, int weeks = 5})`
  - Renders the last `weeks*7` days, week columns × weekday rows (locale week-start via existing `locale_week_start` helper), **non-interactive** (decoration): semantics = one summary label per strip from `heatmap_semantics` (e.g. "Read: 24 of last 35 days"), individual tiles `ExcludeSemantics`
  - Shade rule (local decision, HabitKit-pattern): measurable fraction → 0 / 0.2 / 0.4 / 0.6 / 0.8 / 1.0 steps blended from `surfaceContainerHighest` toward the habit color via `Color.lerp`, always passed through `AppSurfaces.fill` for the full step; frozen = habit color at 50% + snowflake-free (color+icon dot in detail grid only — strip uses shape: frozen tiles are smaller squares, skipped = centered dot, paused = hollow outline, partial = shade steps). Shape-not-color-only encoding is required (M3: selection/state never by color alone; applies equally here)
  - Sizing: `LayoutBuilder` — tile = `(maxWidth - (weeks-1)*gap) / weeks` capped 4–14 dp (**local decision**); below 320 dp container width reduce to 3 weeks rather than shrinking tiles under 4 dp
  - Fill animation: when a day's amount/check-in changes, tile color rides `effectsFast` (1.0/3800) and scale rides `spatialFast` (0.6/800) via the existing `SpringPress`-style retarget-in-build pattern; under reduced motion the standard tokens apply and no pop occurs
  - Placement: trailing/bottom slot of `HabitCard` in Habits feed and Today sections; card corner stays `AppShape.card` (12 dp); strip has no own container (no card-in-card)

- [ ] **Step 1: Write failing tests**

```dart
testWidgets('tile strip: measurable 50% day renders a mid shade distinct from empty and full', (tester) async { /* pump strip with amounts {today: 50}, target 100; assert semantics label and that three tile colors differ */ });
testWidgets('tile strip at 320dp/2x text does not overflow and keeps one semantics node', (tester) async { /* ... */ });
testWidgets('rapid amount changes retarget without stacked tickers', (tester) async { /* pump 5 amount updates at 40ms intervals, pumpAndSettle, no exception */ });
```

- [ ] **Step 2: Run to verify failures**

Run: `flutter test test/features/habit_tile_strip_test.dart`
Expected: FAIL

- [ ] **Step 3: Implement widget + card integration** per Interfaces. Reuse `heatmapDayState` for state; compute fraction from `amounts[key]/targetAmount` for shading. Do not place text/icons on tiles.

- [ ] **Step 4: Run tests**

Run: `flutter test test/features/habit_tile_strip_test.dart test/features/habits_screen_test.dart test/features/m3e_compliance_test.dart && flutter test`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/core/widgets/habit_tile_strip.dart lib/features/habits test/features/habit_tile_strip_test.dart
git commit -m "feat(habits): card tile strip with partial-progress shading"
```

---

### Task 6: Strength UI + floating score label

**Files:**
- Create: `lib/core/widgets/floating_score_label.dart`
- Modify: `lib/features/habits/habit_detail_screen.dart`, `lib/features/habits/widgets/habit_insights_card.dart`, `lib/features/habits/habit_providers.dart`, `lib/core/widgets/check_pill.dart` (optional on-checked callback only if not already present — check first; do not change its visual contract)

**Interfaces:**
- Consumes: `computeHabitStrength` (Task 3); `MotionScope.of(context)` tokens
- Produces:
  - Detail-screen strength card: current score as emphasized `displaySmall` (36sp/44sp, Medium per emphasized scale) with rolling-number animation via existing odometer pattern (`spatialDefault` geometry); series line chart (`fl_chart`) whose reveal fraction animates on `spatialSlow` (0.8/200) with line color on `effectsFast`; semantics: "Strength 72 out of 100, up 3 this week" (compute week delta in insights layer)
  - `FloatingScoreLabel({required String text, required VoidCallback onDone})` — rises 24 dp (**local decision**) on `spatialFast`, fades on `effectsFast`, settles and calls `onDone`; under reduced motion renders static text fades only (standard tokens) or nothing if `tokens.reduced` and caller prefers — implementation must branch on `tokens.reduced` explicitly
  - Wired in Today + Habits check-in handlers: on successful check-in show `+1` (measurable: `+amount` formatted); never on uncheck/undo

- [ ] **Step 1: Write failing tests**

```dart
testWidgets('check-in shows floating label that rises and fades, then removes itself', (tester) async { /* tap CheckPill, pump mid-animation find label, pumpAndSettle find nothing */ });
testWidgets('reduced motion: check-in shows no travelling label', (tester) async { /* MotionScope standard override as in existing motion tests */ });
testWidgets('detail strength card announces score and week delta to semantics', (tester) async { /* ... */ });
```

- [ ] **Step 2: Run to verify failures**

Run: `flutter test test/features/strength_ui_test.dart`
Expected: FAIL (new file `test/features/strength_ui_test.dart` containing the three tests above)

- [ ] **Step 3: Implement** per Interfaces. Chart line reveal: clip chart by animated fraction (geometry → spatial) — do not animate opacity of the whole chart with a spatial spring.

- [ ] **Step 4: Run tests**

Run: `flutter test test/features/strength_ui_test.dart test/features/habit_insights_ui_test.dart test/features/motion_interrupt_test.dart && flutter test`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/core/widgets/floating_score_label.dart lib/features/habits test/features/strength_ui_test.dart
git commit -m "feat(habits): strength score card and floating check-in label"
```

---

### Task 7: Habit-stacking reminders + morning/evening briefings

**Files:**
- Modify: `lib/domain/reminder_planner.dart`, `lib/data/notifications/reminder_coordinator.dart`, `lib/data/notifications/notification_service.dart` (only if payload needs a stacked type — prefer reusing `habit:<id>:<dayKey>:<label>` payload), `lib/core/settings/app_settings.dart`, `lib/core/settings/app_settings_provider.dart`, `lib/features/settings/settings_screen.dart`, `lib/features/habits/habit_editor_sheet.dart` (stacking picker)
- Test: extend `test/domain/reminder_planner_test.dart`; create `test/features/stacked_reminder_test.dart`

**Interfaces:**
- Consumes: `planHabitReminders({...})` (`reminder_planner.dart:49`) — extended with optional `DateTime? anchor` passed through to `schedule.isDueOn(day, anchor: anchor)`; `HabitRepository.checkIn` success path; habit fields `stackAfterHabitId`/`stackDelayMinutes` (Task 2)
- Produces:
  - `ReminderOccurrence? planStackedReminder({required String targetName, required int targetHabitId, required String dayKey, required DateTime triggerCompletedAt, required int delayMinutes, required Set<String> targetCheckedDays, required Set<String> targetPausedDays})` — null if target already checked/paused that day; else occurrence at `triggerCompletedAt + delay`
  - `ReminderCoordinator.onHabitCheckedIn(int habitId, String dayKey)` — after a check-in, finds habits whose `stackAfterHabitId == habitId`, plans via above, schedules through existing notification service; no-op when target done/paused/archived. Cycles (A stacks B stacks A) are allowed but each fires at most once per completion — no loop (each trigger is a distinct user check-in)
  - `AppSettings.briefingMorningMinute` / `briefingEveningMinute` (`int?`, minutes since midnight, following `defaultReminderMinutes` pattern at `app_settings.dart:36,56`, persisted with the same keys discipline — new keys, old keys untouched)
  - Briefing occurrences planned by the coordinator: label = localized summary computed at schedule time ("3 habits due today" — text baked at plan time is a known limitation, documented in code; do not add a background isolate just for this)

- [ ] **Step 1: Write failing tests**

```dart
test('stacked reminder fires delayMinutes after trigger, unless target done/paused', () { /* ... */ });
test('planHabitReminders with anchor: every-3-days habit plans only anchored days', () { /* ... */ });
testWidgets('editor stacking picker saves trigger habit and delay', (tester) async { /* ... */ });
```

- [ ] **Step 2: Run to verify failures**

Run: `flutter test test/domain/reminder_planner_test.dart test/features/stacked_reminder_test.dart`
Expected: FAIL

- [ ] **Step 3: Implement planner + coordinator + settings.** Editor UI: connected button group / picker for trigger habit (options: None + active build habits) and delay stepper (0/5/15/30 min presets — local decision); 48 dp targets; sentence-case labels ≤3 words.

- [ ] **Step 4: Run tests**

Run: `flutter test test/domain/reminder_planner_test.dart test/features/stacked_reminder_test.dart && flutter test`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/domain/reminder_planner.dart lib/data/notifications lib/core/settings lib/features/settings lib/features/habits/habit_editor_sheet.dart test/domain/reminder_planner_test.dart test/features/stacked_reminder_test.dart
git commit -m "feat(reminders): habit stacking and daily briefings"
```

---

### Task 8: Shareable year card + habit templates

**Files:**
- Create: `lib/domain/habit_templates.dart`, `lib/data/export/share_card_service.dart`, `test/domain/habit_templates_test.dart`, `test/features/share_card_test.dart`
- Modify: `lib/features/habits/habit_detail_screen.dart` (overflow "Share year card"), `lib/features/onboarding/onboarding_screen.dart`, `lib/features/habits/habit_editor_sheet.dart` ("Start from template" entry), `lib/l10n/app_en.arb` (+ es/pt/ar scaffolds)

**Interfaces:**
- Consumes: `share_plus ^13.3.1` (already a dependency); `heatmapDayState` + amounts (Tasks 3, 5); `AppSurfaces.fill/onAccent`
- Produces:
  - `class HabitTemplate { final String id; final String categoryKey; final String nameKey; final HabitKind kind; final HabitScheduleType scheduleType; final List<int>? weekdays; final int? targetPerWeek; final int? intervalDays; final int? targetPerMonth; final double? targetAmount; final String iconKey; final int colorRole; }` and `const List<HabitTemplate> kHabitTemplates` — ≥12 templates across Health/Mind/Work/Home/Quit (Strides-pattern breadth, original names/copy; every entry must construct a valid `HabitSchedule` via `scheduleFromFields`)
  - `ShareCardService.renderYearCard({required Habit habit, required List<HeatmapDayState> days, required String yearLabel, required Brightness brightness, required M3EColorScheme scheme}) -> Future<File>` — renders an off-screen `RepaintBoundary` widget (not a screenshot of the live screen): habit name (emphasized `headlineSmall`), 53×7 tile grid reusing strip shading rules, current/best streak chips; abstract decorative shape allowed here only (image/decorative element per M3 — never behind text blocks in-app); exports PNG via `SharePlus`
  - Onboarding: template grid replaces/augments the current 3 starter habits (keep "Drink water/Move/Read" as first three Health templates); tapping a template pre-fills the editor sheet with the template applied — user confirms, nothing auto-creates silently

- [ ] **Step 1: Write failing tests**

```dart
test('every template builds a valid schedule and has unique id/nameKey', () { /* ... */ });
testWidgets('year card renders grid + streak text off-screen and exports a non-empty PNG', (tester) async { /* mock share_plus channel per existing test patterns; assert file exists and >0 bytes */ });
```

- [ ] **Step 2: Run to verify failures**

Run: `flutter test test/domain/habit_templates_test.dart test/features/share_card_test.dart`
Expected: FAIL

- [ ] **Step 3: Implement** per Interfaces. Colors on the card must pass the same `AppSurfaces.fill` ≥3:1 rule as in-app (test asserts contrast for each template color).

- [ ] **Step 4: Run tests**

Run: `flutter test test/domain/habit_templates_test.dart test/features/share_card_test.dart test/features/onboarding_test.dart && flutter test`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/domain/habit_templates.dart lib/data/export/share_card_service.dart lib/features "test/domain/habit_templates_test.dart" "test/features/share_card_test.dart"
git commit -m "feat: shareable year card and habit template catalogue"
```

---

### Task 9: Editor UI for new schedule types

**Files:**
- Modify: `lib/features/habits/habit_editor_sheet.dart`, `lib/features/habits/habit_providers.dart`
- Test: create `test/features/habit_editor_schedules_test.dart`

**Interfaces:**
- Consumes: `ConnectedChoiceGroup` (`lib/core/widgets/connected_choice_group.dart`, tonal connected button group per M3 — segmented buttons are deprecated, do not use them); `HabitSchedule.everyNDays/monthlyTarget` (Task 3); repository create/update fields (Task 2)
- Produces: schedule picker options in order: Daily · Weekdays · Weekly target · Monthly target · Every N days. Conditional sub-fields: weekday chips (existing), weekly stepper (existing), monthly stepper 1–31, interval stepper 2–14 days (**local decision** ranges). All steppers wrapped to 48×48 dp hit areas (`ChipHitArea` pattern). Quit habits hide schedule options (existing behavior preserved).
- Validation (inline, announced via semantics): monthly target ≥1; interval ≥2; weekday selection non-empty when Weekdays chosen. Save is disabled until valid — never silently coerce.

- [ ] **Step 1: Write failing widget tests**

```dart
testWidgets('choosing Every 3 days shows interval stepper and saves intervalDays=3', (tester) async { /* ... */ });
testWidgets('monthly target stepper caps at 31 and requires >= 1', (tester) async { /* ... */ });
testWidgets('editing an existing every-N-days habit round-trips its anchor (createdAt)', (tester) async { /* schedule unchanged when only name edited */ });
```

- [ ] **Step 2: Run to verify failures**

Run: `flutter test test/features/habit_editor_schedules_test.dart`
Expected: FAIL

- [ ] **Step 3: Implement** per Interfaces. Motion: option morphs use the connected group's built-in shape morph (selected round↔square) — no custom animation. Conditional fields enter with `SpringEntrance` only (spatialDefault + effectsDefault separate controllers).

- [ ] **Step 4: Run tests**

Run: `flutter test test/features/habit_editor_schedules_test.dart test/features/habits_screen_test.dart test/features/quit_habits_ui_test.dart && flutter test`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/features/habits test/features/habit_editor_schedules_test.dart
git commit -m "feat(editor): interval and monthly-target schedule options"
```

---

### Task 10: Responsive reconciliation — expanded rail at ≥840 dp + breakpoint matrix

**Files:**
- Modify: `lib/features/shell/app_shell.dart` (lines 193–200 region), `doc/motion_audit.md` (decision note)
- Create: `test/features/rail_threshold_test.dart`

**Interfaces:**
- Consumes: `AppBreakpoints.mediumMax = 840`, `largeMin = 1200` (`app_breakpoints.dart:20,23`); `M3ENavigationRail` collapsed width 96 dp / expanded 220–360 dp per M3 tokens (**From M3** via `component-tokens.md`: collapsed `ContainerWidth 96`, expanded `ContainerWidthMinimum 220 / Maximum 360`)
- Produces (decision, recorded here so implementers don't re-litigate): `expanded = width >= AppBreakpoints.mediumMax` (840), **replacing** the current `>= largeMin` at `app_shell.dart:199`. Rationale: M3 layout reference assigns standard expanded rail to expanded windows (840–1199); the 1200 threshold was a local decision that left 840–1199 with a collapsed rail plus a secondary section — inconsistent. `expandedWidth` stays pinned at 220 (M3 minimum; a local choice within the published 220–360 range). Short-height fallback (`_kShortHeight = 500`, `app_shell.dart:28`) is retained as a documented local decision.

- [ ] **Step 1: Write failing tests**

```dart
// For each width in [320, 599, 600, 839, 840, 1199, 1200, 1599, 1600]:
// pump AppShell at that size (surface size override as in adaptive_layout_test):
//   <600 -> M3ENavigationBar; >=600 -> rail;
//   600-839 -> collapsed rail; >=840 -> expanded rail;
//   secondary destinations (Search, Archived) present in rail at >=840.
// Also: resize 840 -> 500 -> 840 mid-session preserves branch + scroll state.
```

- [ ] **Step 2: Run to verify failure**

Run: `flutter test test/features/rail_threshold_test.dart`
Expected: FAIL at 840–1199 (rail currently collapsed until 1200)

- [ ] **Step 3: Implement** the one-line threshold change + comment update citing M3 expanded-window guidance; update `doc/motion_audit.md` with From-M3-vs-local-decision note.

- [ ] **Step 4: Run tests**

Run: `flutter test test/features/rail_threshold_test.dart test/settings_and_layout_test.dart test/core/adaptive_layout_test.dart && flutter test`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/features/shell/app_shell.dart test/features/rail_threshold_test.dart doc/motion_audit.md
git commit -m "fix(shell): expanded navigation rail from 840dp per M3 breakpoints"
```

---

### Task 11: Sync, l10n, accessibility, and full-gate verification

**Files:**
- Modify: `lib/data/sync/sync_coordinator.dart` (+ envelope/merge files it references), `lib/l10n/app_en.arb`, `app_es.arb`, `app_pt.arb`, `app_ar.arb`, `README.md`, `CHANGELOG.md`, `doc/motion_audit.md`
- Test: extend `test/data/backup_roundtrip_v10_test.dart` (Task 2), `test/core/l10n_parity_test.dart` coverage via existing gates, `test/features/accessibility_test.dart` additions

**Interfaces:**
- Consumes: all prior tasks
- Produces: folder-sync envelopes carry `habit_skips` (uuid-keyed, LWW like freezes) and new habit/routine fields; tombstones on habit delete already cascade — skips must not resurrect after merge (assert in test). All new user-facing strings in EN + ES, PT/AR scaffolds per existing convention (core UI translated, remainder falls back — CI-gated completeness must still pass).

- [ ] **Step 1: Write failing tests**

```dart
test('sync merge: skip created on device B survives merge on A; deleted habit skips do not resurrect', () { /* ... */ });
testWidgets('all new controls have labels; 2x text + RTL pass has no overflow on Today/editor/detail', (tester) async { /* ... */ });
```

- [ ] **Step 2: Run to verify failures**

Run: `flutter test test/data/backup_roundtrip_v10_test.dart test/features/accessibility_test.dart`
Expected: FAIL (sync/l10n not yet updated)

- [ ] **Step 3: Implement** sync registration for `HabitSkips` + new columns in export/sync payloads; l10n strings; semantics labels for strength card, tile strip summary, Skip action, stacking picker, briefings.

- [ ] **Step 4: Run the full gates**

Run: `flutter analyze && dart format --output=none --set-exit-if-changed lib test integration_test test_driver && flutter test`
Expected: all clean/green.

Run: `flutter test integration_test -d linux` (backup round-trip e2e + perf suite)
Expected: PASS; perf p90 budgets unchanged or better — if ambient/tile-strip work regresses p90, fix per-widget before proceeding (do not raise budgets silently).

- [ ] **Step 5: Docs + commit**

Update `README.md` feature list, `CHANGELOG.md` (unreleased section: schema v10, strength score, schedules, time blocks, stacking, share card), `doc/motion_audit.md` (dated section: From-M3 vs local decisions for α values, shade steps, tile caps, floating-label travel).

```bash
git add lib/data/sync lib/l10n README.md CHANGELOG.md doc/motion_audit.md test
git commit -m "feat: sync/l10n/a11y for v10 features and full verification gates"
```

---

### Task 12: Deferred P1 — separate follow-up plans (do NOT implement in this plan)

Each item below needs its own spec + plan + tranche decision before work starts (writing-plans scope check: independent subsystems):

1. **Target tracker with pace line** (Strides): `targetTotal` + `targetDate` columns (schema v11), pace engine (expected-by-today vs actual, projected date), detail chart with on-track indicator (icon + label, never color alone), Average (rolling) view in stats.
2. **Health auto-logging** (Streaks): `HealthAutoLogger` interface with Health Connect (Android) / HealthKit (iOS) adapters behind permission-gated settings; auto check-ins carry `amount` from source data; manual override always wins.
3. **Timer habits** (Streaks/Habitify): countdown/stopwatch session for duration-measurable habits; completion writes the elapsed amount; Live-Activity-style persistent notification where platform allows.
4. **Routine runner** (Fabulous/Routinery): sequential step-through of a Routine with per-step timer ring (`spatialDefault` step transitions, `effectsFast` ring color), skippable steps, pause/resume.
5. **Optional self-rewards** (Habitica, sanitized): user-written treats unlocked by milestones, redeemable from the token wallet screen — no currency loss, ever.
6. **Mood tap on Today** (Habitify): one-tap emoji per day stored alongside to-me notes; correlation view deferred until data exists.

---
