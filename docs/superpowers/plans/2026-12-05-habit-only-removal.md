# Habit-Only Tasks Removal Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove Tasks end-to-end (UI, routing, domain, sync, backup, DB) so NowPill is a habit tracker only, with habit behavior unchanged.

**Architecture:** Move shared `CheckPill` out of `features/tasks/` first, then delete UI surface, then domain/sync/export task branches, then DB tables/DAOs with schema bumps (DB 8→9, export 8→9), then l10n/docs/tests sweep. Each slice compiles.

**Tech Stack:** Flutter/Dart 3.14, Drift, Riverpod codegen, go_router, material_3_expressive 1.2.3 (pinned), motor.

**Spec:** Approved in-session design (2026-12-05): full removal, alpha/no users, old backups tolerated-and-ignored, Today FAB removed outright, Tags die with Tasks, bubbly pass is a follow-up project.

## Global Constraints

- No new dependencies; no habit-behavior changes.
- Generated code via `dart run build_runner build` and `flutter gen-l10n` only.
- All 4 locales (en/es/pt/ar) stay completeness-gated; remove task strings from every ARB.
- Verify every slice: `flutter analyze`, `dart format --output=none --set-exit-if-changed lib test integration_test`, `flutter test`.
- Final grep gate: no `Task` types/references in `lib/` (historical CHANGELOG exempt).

## Review Focus

- Existing dev DB at schema v8 upgrades without crash and loses only task tables.
- A v≤8 backup still imports habits/chat; task keys ignored, no crash.
- Branch-index shift (Tasks was shell branch 1) breaks no nav/deep-link behavior.
- A sync envelope from an old build containing task kinds merges habits, ignores task kinds.
- Old `nowpill://…/tasks…` deep links land on NotFound, not a crash.

---

### Task 1: Move `CheckPill` to `core/widgets`
**Files:** Move `lib/features/tasks/widgets/check_pill.dart` → `lib/core/widgets/check_pill.dart`; fix imports in `habit_card.dart`, today/task surfaces.
- [ ] Move file, adjust relative imports (`../../core/...` → `../motion/...` etc.)
- [ ] `flutter analyze` clean (behavior unchanged)

### Task 2: UI + routing removal
**Files:** Delete `lib/features/tasks/**`; modify `app_router.dart`, `app_shell.dart`, `today_view_model.dart`, `today_providers.dart`, `today_screen.dart`, `planner_*`, `search_*`, `stats_*` (tag donut, task series), home-screen widget snapshot.
- [ ] Branch indices 0..3 = Today/Habits/Stats/Chat; badges updated
- [ ] Today progress counts habits only; Today FAB removed
- [ ] Old task deep links → NotFound
- [ ] `flutter analyze` clean

### Task 3: Domain, sync, reminders, export
**Files:** `sync_merge.dart`, `sync_providers.dart`, `reminder_planner.dart`, `reminder_coordinator.dart`, `notification_service.dart`, `notification_action_handler.dart`, `stats_engine.dart`, `weekly_review.dart`, `search.dart`, `export_service.dart`, `deep_link_parser.dart`, `quick_add_parser.dart` (delete if task-only), enums.
- [ ] Sync kinds `tasks/taskLists/subtasks/taskTags/tags` gone; unknown kinds skipped
- [ ] Export schema 9; ≤v8 import ignores task keys
- [ ] `flutter analyze` clean

### Task 4: Data layer
**Files:** `tables.dart`, `app_database.dart`, delete `tasks_dao.dart`/`tags_dao.dart`/`task_repository.dart`/`task_list_repository.dart`, `undo_delete.dart`.
- [ ] DB schema 9 migration drops `TaskTags, Subtasks, Tasks, TaskLists, Tags`
- [ ] `dart run build_runner build`; `flutter analyze` clean

### Task 5: l10n, docs, tests sweep
**Files:** `lib/l10n/*.arb`, README, `pubspec.yaml`, `store/`, `test/**`, `integration_test/**`.
- [ ] Task strings removed from all ARBs; `flutter gen-l10n`
- [ ] Task tests deleted/excised; new: migration test, export v9 round-trip, v8-ignore test, 4-tab shell test
- [ ] `flutter test` green; grep gate clean

---
Self-review: all spec sections map to Tasks 1–5; Review Focus items each owned (migration→T4, backup→T3/T5, branch shift→T2, sync tolerance→T3, deep links→T2). Bubbly pass explicitly deferred to follow-up plan.
