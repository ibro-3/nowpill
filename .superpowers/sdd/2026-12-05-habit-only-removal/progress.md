# SDD ledger — plan: docs/superpowers/plans/2026-12-05-habit-only-removal.md
Pre-flight: T1 produces core/widgets/check_pill consumed by T2+ — move first, no conflicts found.
Ruling: execute inline in current branch (user said proceed, existing feature branch context) — costs: no worktree isolation.
Task 1-5: complete (commits pending, tests: flutter analyze clean; flutter test --concurrency=4 → 557 passed; integration app_test + backup_roundtrip on linux → passed)
Ruling: version bump 0.16.0+23 + CHANGELOG Unreleased habit-only entry — breaking removal warrants minor bump; cost if wrong: release tooling expectations.
Ruling: _migrateToV3 task identity backfills removed (v9 drops tables anyway) — cost: none for habit rows.
Ruling: backup_roundtrip Import taps now scrollUntilVisible — tile was below fold at 420x900; cost: none.
