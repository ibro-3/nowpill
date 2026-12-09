# NowPill Expressive Evolution — Design (Option A)

Date: 2026-12-08 · Status: approved direction (user chose A, 2026-12-08)
Baseline: NowPill v0.16.0, schema/backup v9, habit-only.

## Intent

Evolve NowPill from a strong local-first habit tracker into the most
delightful one: competitor-proven views and intelligence, carried by
pervasive spring micro-motion — without accounts, cloud sync, ads, or
punitive streak mechanics.

## Goals

1. Make the daily loop answer “what next?” in one glance (Up Next, swipe).
2. Make long-term progress glanceable (Grid year view, Habit Score).
3. Make routines *acted*, not just listed (guided Routine Runner with timers).
4. Make insights actionable (correlations, streak risk, adaptive reminders).
5. Make every interaction spring-driven under the existing `MotionTokens`
   system; reduce-motion flattens all of it.

## Non-goals / anti-goals

- No account, server, social feed, or subscription.
- No punishment for misses (freeze tokens + vacation neutrality stay).
- No re-adding Tasks (removed end-to-end in v0.16).
- No hero moment per screen: M3 guidance is one or two per product.
  All-done celebration remains hero #1; a 365-day milestone may become #2.
- Animations must never hide content from semantics or tests
  (`alwaysIncludeSemantics` pattern already in use).

## Competitor synthesis

| Source | Adopt | Adapt / reject |
|---|---|---|
| Loop Habit Tracker | Habit Score (replayed, decaying), rich widgets | — |
| HabitKit | GitHub-style year grid as a home view | Grid-only homescreen rejected |
| Habitify | Day grouped by routine/time; per-habit timers; dashboard heatmap | Cloud/subscription rejected |
| Routinery | Guided step-by-step routine runner | Rigid no-skip flows rejected |
| Streaks | Health auto check-in (opt-in, local), simplicity | Apple-only rejected |
| Finch | Day reflections; gentle companion feedback | Pet-care obligations rejected |
| Habitica | Visible progression (badges/levels) | HP-loss punishment rejected |

## Product design

### Today
Emphasized greeting; one contained **Up Next** hero card (next due habit +
usual completion time) at the 32dp extra-large-increased corner step;
swipe-to-check due rows; Done collapses with a spring; quit habits remain a
separate tertiary-wash containment. All-done celebration unchanged.

### Habits — view modes
Connected button group (M3 Expressive replacement for segmented buttons):
**List** (current grouped cards), **Grid** (per-habit trailing-year heatmap
rows with streak + score trailing meta; tap opens detail), **Timeline**
(deferred to Phase 1b; grouped by routine + reminder time). Session-only
selection, mirroring `RoutineFilterNotifier` patterns; later promote to a
persisted setting if usage warrants.

### Habit Score (domain, pure Dart)
Derived by replay — never stored mutable state, so backfill/refunds stay
automatic exactly like streaks. Day-based: a goal-met scheduled day moves
score toward 100 (`score += (100 − score) × 0.22`); a fully-elapsed missed
scheduled day decays it (`score × 0.82`); today-not-yet, unscheduled,
paused (vacation) and frozen days are neutral. Weekly-target: a met week
gains ×0.35 toward 100, an elapsed missed week decays ×0.75; the current
unmet week is neutral. Quit habits: a clean day gains like a completion, a
relapse decays ×0.45, paused days neutral. Constants are **design
decisions** (not M3 values) and live in one place in the engine.

### Routine Runner (Phase 1b)
Full-screen guided flow per routine/order: one habit at a time, timer ring
for timer habits (Phase 3), skip always available, wavy determinate
progress, completion morphs into the next card. Ends in the existing
all-done bloom — no second celebration.

Phase 1b as shipped (2026-12-08): Up Next hero + swipe-to-check + Runner MVP
(route `/runner/:routineId`, entered from the Up Next card when its routine
has 2+ habits remaining; calm finish state instead of a second bloom).
Deferred: card→detail container transform (Hero) pending an on-device
flight check — the morphing icon is not a safe Hero shuttle yet.

### Insights v2, templates, challenges (Phase 2, schema v10 additive)
Check-in notes + optional mood (linked note↔habit↔day); correlation and
time-of-day insights; streak-risk surfacing; adaptive reminder suggestions
(derived from usual completion time, never auto-applied); template packs;
habit stacking (“after X”); expanded milestones and a trophy shelf;
locally rendered shareable year card. Backup becomes v10 and still imports
v1–v9; folder sync reuses LWW merge + tombstones.

Phase 2a as shipped (2026-12-08): schema v10 (check-in `completedAt` +
`mood`, `habit_skips` table), skip-days neutral via `neutralDaysProvider`,
mood capture (long-press a checked Today tile), usual-hour + average-mood
insight rows, and the adaptive "Remind me then" suggestion. Deferred to
Phase 2b plans: interval/at-most schedules, habit stacking, templates /
challenges / trophy shelf, CSV export + Loop import, shareable year card,
correlation and streak-risk insights.

Phase 2b as shipped (2026-12-08): schema v11 (every-N-days and monthly-day
schedules anchored at creation, inclusive end dates, at-most goal mode with
implicit-clean elapsed days), streak-risk card on Stats, and completion-
partner lift on habit Insights. Remaining Phase 2 items → Phase 2c:
habit stacking, templates/challenges/trophy shelf, CSV export + Loop
import, shareable year card.

Phase 2c as shipped (2026-12-08): schema v12 (stacking column), CSV
export + import (NowPill long format and Loop's wide `Checkmarks.csv`;
Loop ZIP/.db import deferred — no zip dependency, extracted CSV works),
template packs incl. a 28-day end-dated challenge, trophy shelf,
stacking-aware Runner ordering + Up Next label, and the shareable year
card (local PNG via share sheet). Phase 2 is complete; Phase 3
(timer habits, health auto-check-in, widget v2) and Phase 4 (audit)
remain.

### Automation (Phase 3)
Timer habits; Health Connect / HealthKit auto check-ins, opt-in per habit,
processed locally; heatmap + score widgets.

Phase 3a as shipped (2026-12-08): session-only focus timer on every Runner
step (countdown / stopwatch / Pomodoro, Ticker-driven ring that flattens
under reduced motion). Phase 3b (health auto check-in) needs the `health`
plugin, platform permissions and a device; Phase 3c (heatmap + score
widgets) is native RemoteViews/WidgetKit work. Both remain open.

Phase 3b as shipped (2026-12-08, schema v13): opt-in per-habit Steps /
Active calories auto check-in through an injectable `HealthService`
(Health Connect / HealthKit), idempotent and target-gated, with manifest
permissions and the iOS usage string. Plugin calls and the iOS HealthKit
entitlement still need on-device/macOS verification.

Phase 3c as shipped (2026-12-09, Android): the widget snapshot now carries
a trailing 35-day heatmap window and the strongest habit score; the Score
and Heatmap home-screen widgets render from it (compiled in an APK debug
build). The iOS WidgetKit views for the same data are deferred to Xcode on
macOS rather than shipped unverified.

## Motion design

- **From M3:** spatial springs for geometry (moves/resizes/re-corners may
  overshoot); effects springs for colour/opacity (damping 1.0, never
  overshoot); corner radii only from the 10-step scale
  (0/4/8/12/16/20/28/32/48/full); `inner = outer − padding`; ≥48dp targets;
  container roles are fills only (foregrounds use `on*` roles or the
  existing luminance-checked `AppSurfaces` helpers); emphasized type only
  for selection/actions/headlines.
- **Design decisions (not in M3):** stagger 60ms/item capped at 180ms and
  18dp rise (already the house values in `SpringEntrance`); score
  constants above; press depths already in `SpringPress`.
- New moments: card→detail container transform, List↔Grid cascade
  entrance (one controller per row via existing `SpringEntrance`),
  Runner step travel, score-counter rolls (reuse `StreakOdometer`), chart
  draw-on in Phase 2. All retarget in flight (existing pattern), all
  flatten under reduced motion (`MotionScope`), all covered by the
  existing interrupt + frame-budget perf suites extended per phase.

## Architecture & constraints

- Domain engines stay pure Dart, no Flutter imports (`lib/domain/`):
  new `habit_score.dart` mirrors `streak_engine.dart` shape and reuses
  `dayMeetsGoal`, `isDueOn`, `daysBetween`.
- UI consumes score via a hand-written Riverpod provider family
  (`habitScoreProvider`), following the Drift-provider workaround
  documented in `doc/m3e_spike_decision.md` — no new codegen.
- No new dependencies for Phase 1. `material_3_expressive` stays pinned
  1.2.3; springs from `motor`, shapes from `material_new_shapes`.
- L10n: new strings in EN + ES fully; PT/AR core labels, remainder tracked
  in the existing pending-translation flow. CI ARB-parity must stay green.
- Accessibility gates: semantics labels on new controls, 320dp + 2× text
  and RTL layout tests, role-pair contrast tests for any new surface.

## Phasing

- **Phase 1 (this plan):** Habit Score engine + provider; Habits
  List/Grid view toggle with YearHeatmap rows; l10n; widget tests.
- **Phase 1b:** Up Next hero, swipe-to-check, container transform,
  Routine Runner MVP.
- **Phase 2:** schema v10 — check-in notes/mood, Insights v2, adaptive
  reminders, templates, stacking, challenges/trophies/share card.
- **Phase 3:** timer habits, health auto check-in, new widgets.
- **Phase 4:** fourth full M3E + motion audit, device perf pass.

## Risks

Grid entrance jank (one entrance controller per row, cells are static
containers — same budget approach as the year heatmap); score constants
feeling wrong (single constants block, unit-pinned); scope creep toward
Habitica/Finch (non-goals above are the guardrail).
