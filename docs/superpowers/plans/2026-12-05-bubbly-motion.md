# Bubbly Motion + Softer Look Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Add bubbly press/check pops and softer shapes/color presence to the habit-only app, keeping M3 spatial/effects spring rules and reduced-motion behavior.

**Architecture:** Upgrade `SpringPress` to let spatial overshoot through; add a `BubbleBurst` micro-celebration inside `CheckPill` (spatial travel + effects fade, skipped when reduced); reuse `_NavIconWiggle` on the compact nav bar; add bounded `SpringEntrance` to the Habits list; strengthen `AmbientBackdrop` alpha/drift; bump low-density radii to the M3 32dp step via a new `AppShape.heroIncreased` token and planner sheet to 20dp.

**Tech Stack:** Flutter/Dart, `motor` springs via `MotionTokens`, `material_3_expressive` 1.2.3 pinned.

**Spec:** Approved in-session design 2026-12-05 (Approach B, both motion + shape/color), refreshed after habit-only Project 1. No new hero moment: all-done celebration remains the single hero.

## Global Constraints

- Spatial springs drive geometry (scale/position, may overshoot); effects springs drive color/opacity (never overshoot). No ad-hoc curves/durations in feature code — every animation reads `MotionTokens` via `MotionScope` and retargets in `build`.
- Reduced motion (Settings Standard or OS `disableAnimations`): presses keep the standard spring, bubble burst and entrances render statically/absent.
- 48dp targets, contrast floors, and `alwaysIncludeSemantics` on entrances unchanged.
- Verify per task: `flutter analyze`, `dart format --set-exit-if-changed`, targeted `flutter test`; full suite at the end.

## Review Focus

- Rapid double-tap on `CheckPill` mid-burst: no stacked tickers, settles checked/unchecked correctly.
- Burst overflow clipping inside habit/task cards at 320dp and 2x text.
- Press overshoot on the Habits FAB does not swallow the tap or fight `M3EFab` semantics.
- Backdrop alpha increase does not drop text contrast (decoration stays behind content, low alpha).
- Nav wiggle on the compact bar does not double-animate with the package indicator pop in a nauseating way (tilt stays the existing ±8° sequence).

---

### Task 1: `SpringPress` overshoot + prominent call sites
**Files:** Modify `lib/core/motion/spring_press.dart`; `lib/features/habits/habits_screen.dart` (FAB), `lib/features/habits/habit_editor_sheet.dart` (verify existing 0.94 sites stay).
- [ ] Scale mapping uses bounded overshoot `clamp(-0.25, 1.45)` instead of `clamp(0, 1)`
- [ ] Habits FAB wrapped in `SpringPress(pressedScale: 0.90)`
- [ ] Test: press/release records scale < pressedScale+ε during press and > 1.0 during release overshoot

### Task 2: `BubbleBurst` in `CheckPill`
**Files:** Create `lib/core/motion/bubble_burst.dart`; modify `lib/core/widgets/check_pill.dart`.
- [ ] `BubbleBurst({required playToken, required colors})`: 8 deterministic circles, travel ~26dp (design decision), spatial pop + effects fade, one `CustomPaint`, `IgnorePointer`/`ExcludeSemantics`, empty when `playToken == 0` or reduced
- [ ] `CheckPill` increments token only on unchecked→checked and only when not reduced; burst paints above the pill, `Clip.none`
- [ ] Tests: burst appears on check, absent under reduced motion, gone after settling

### Task 3: Nav wiggle parity (compact bar)
**Files:** Modify `lib/features/shell/app_shell.dart`.
- [ ] Compact `M3ENavigationBarDestination`s use `_NavIconWiggle` for icon + selectedIcon, mirroring the rail
- [ ] Existing shell/widget tests still pass

### Task 4: Habits list entrances
**Files:** Modify `lib/features/habits/habits_screen.dart`.
- [ ] Each habit row wrapped in `SpringEntrance(index: position)` keyed by habit id (existing 60ms/180ms cap applies)
- [ ] Widget test: rows become visible (opacity reaches 1) with bounded pumps

### Task 5: Softer shapes + backdrop presence
**Files:** Modify `lib/core/theme/app_surfaces.dart`, `lib/features/today/today_screen.dart`, `lib/features/planner/planner_sheet.dart`, `lib/core/motion/ambient_backdrop.dart`.
- [ ] `AppShape.heroIncreased = 32` (M3 extra-large-increased step); Today hero + all-done banner 28→32; planner sheet top 16→20 (`panel`)
- [ ] Backdrop alphas ~0.08–0.10, drift reach 22→28dp (design decisions)
- [ ] `flutter test` (320dp/2x regressions) + full suite green; perf suite noted if regressed

---
Self-review: every approved-design item maps to a task; Review Focus items owned (rapid taps→T2 test + existing motion_interrupt suite, clipping→T2/T5 tests, FAB→T1, contrast→T5, double-pop→T3 reuse of existing sequence).
