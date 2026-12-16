> **Status: shipped** (see `CHANGELOG.md`). Remaining unchecked steps are ENV-gated (device/store) and deferred; the plan is kept for history.

# NowPill Phase 3 (Automation) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Phase 3 of the evolution spec: timer habits in the Runner, opt-in Health Connect/HealthKit auto check-ins, and heatmap/score home-screen widgets.

**Architecture:** 3a is pure-Dart and testable in this environment: a session-only `HabitTimerSession` domain model (countdown / stopwatch / Pomodoro) driven by a widget `Ticker` inside the Runner step. 3b needs a new `health` plugin dependency plus Android/iOS permission configuration and a physical device; 3c needs native RemoteViews/WidgetKit code and an Android/iOS build. They are split out so each can be accepted independently.

**Tech Stack:** Flutter/Dart 3.14, `material_3_expressive` 1.2.3 (pinned), `motor` (via existing `MotionTokens`), Riverpod 3, `flutter gen-l10n` ARBs. No schema change in 3a (timers are session-only).

**Spec:** `docs/superpowers/specs/2026-12-08-nowpill-expressive-evolution-design.md` (Phase 3).

## Global Constraints

- Local-first; health data (3b), if ever added, is read on-device only and never leaves the device.
- 3a adds no storage: the timer is UI state; logging stays the normal check-in.
- Motion: existing tokens only; the timer ring reuses `SpringWavyProgressBar` (flat under reduced motion). Timer ticks are time-driven, not springs (same category as the ambient clock).
- New l10n keys: EN complete with descriptions; ES/PT/AR translated. `flutter gen-l10n` must be clean.
- Gates: `flutter analyze`, format on touched files, targeted tests; full `flutter test` at the end.

## Review Focus

- Pause must not advance the session (ticker stopped, no drift on resume).
- Pomodoro phase transitions at exact boundaries (focus→rest when focus elapses) and completed count only increments once per focus.
- Countdown clamps at zero and never goes negative; switching mode resets cleanly.
- The ticker is disposed with the widget and no timer remains pending at test teardown.

---

### Task 3a: Timer habits (this environment)

**Files:**
- Create: `lib/domain/habit_timer.dart`, `lib/features/runner/widgets/habit_timer_card.dart`
- Modify: `lib/features/runner/routine_runner_screen.dart` (timer toggle + card below the actions)
- Modify: l10n ARBs
- Test: `test/domain/habit_timer_test.dart`, `test/features/habit_timer_widget_test.dart`

**Interfaces:**
- Produces: `enum TimerMode { countdown, stopwatch, pomodoro }`, `enum PomodoroPhase { focus, rest }`, `class HabitTimerSession` with `mode`, `elapsed`, `running`, `countdownTarget`, `start()`, `pause()`, `reset()`, `tick(Duration)`, `setMode(TimerMode)`, `setCountdownTarget(Duration)`, `Duration get remaining`, `PomodoroPhase get phase`, `int get completedPomodoros`, `double get progress`.

- [x] **Step 1: Write failing tests** (domain + widget).
- [x] **Step 2: Run — FAIL.**
- [x] **Step 3: Implement.**
- [x] **Step 4: Run targeted suites — PASS.**

### Task 3b: Health auto check-in

- [x] **Step 1:** Add `health` 14.0.0 (pub.dev reachable; Android toolchain already met its compileSdk 37 / AGP 9.1+ / Gradle 9.3.1 requirements).
- [x] **Step 2:** Schema v13 (`Habits.healthMetric`, guarded migration, export/sync v13) with schema + raw-migration tests.
- [x] **Step 3:** `HealthService` abstraction (`lib/core/platform/health_service.dart`, real impl over the plugin, unsupported platforms report false) and `HealthAutoCheckinService` (idempotent, target-gated, permission-aware) with a fake-service test suite; wired to app start/resume in the shell.
- [x] **Step 4:** Editor metric picker (Off / Steps / Active calories, numeric goal required) + l10n; Android manifest permissions/rationale filter; iOS `NSHealthShareUsageDescription`.
- [ ] **Step 5:** On-device verification (Health Connect / HealthKit) and the iOS HealthKit entitlement in Xcode — requires a physical device and macOS; unit tests use the fake, so the plugin calls themselves are unverified here.

### Task 3c: Heatmap/score widgets v2

- [x] **Step 1:** Snapshot v3 data: `WidgetDay` trailing 35-day window (paused/skipped excluded) and the strongest habit's score, computed in `WidgetSnapshotController`, serialized in `WidgetSnapshot.toJson`, unit-tested.
- [x] **Step 2:** Android providers `NowPillScoreWidgetProvider` (percentage + top score + streak) and `NowPillHeatmapWidgetProvider` (5×7 grid shaded by completion), their layouts/info XML, strings, manifest receivers, and refresh wiring.
- [x] **Step 3:** APK build verifies the Kotlin/XML compile (see verification below).
- [ ] **Step 4:** iOS WidgetKit score/heatmap views: the snapshot JSON already carries the data, but the Swift views cannot be compiled or checked without Xcode on macOS, so they are deferred to that environment rather than shipped unverified.

### Task 3 full verification (after 3b/3c)

- [ ] `flutter analyze` clean; full `flutter test` PASS; device check for timers/health/widgets.

## Self-review notes

- Spec coverage: timers ✔ (3a), health auto check-in → 3b, widgets v2 → 3c.
- Review Focus items map to 3a tests: pause, pomodoro boundary, countdown clamp, ticker disposal.
