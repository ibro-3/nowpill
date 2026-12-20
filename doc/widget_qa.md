# Widget QA evidence

Emulator: `Medium_Phone_API_37.0` (Android 17 / API 37, 1080×2400, headless).

The full checklist lives in the plan (Task 6). This file records what has actually
been run. Rows are added as tasks land; anything the emulator cannot exercise is
marked `[ENV]` with the reason.

## Task 1 — snapshot v4 + freshness

| Check | Result |
| --- | --- |
| APK builds with the new Kotlin (assembleGithubDebug) | PASS |
| Widget providers registered (dumpsys appwidget) | PASS — 4 providers, `widgetCategory=1` |
| Dart widget tests (snapshot v2/v3/v4, action) | PASS — 28 tests |
| Midnight date change → dim + "as of" caption | DEFERRED to Task 6 |
| Reboot → alarm reschedules | DEFERRED to Task 6 |
| App update → `MY_PACKAGE_REPLACED` reschedules | DEFERRED to Task 6 |

Deferred because headless uiautomator widget placement crashed the emulator twice;
Task 6 is the dedicated harness and owns the interactive matrix.

## Task 2 — routine launcher widget

| Check | Result |
| --- | --- |
| APK builds with the routine provider (assembleGithubDebug) | PASS |
| Dart navigation tests (parser + Today handoff + snapshot v4) | PASS — 37 tests |
| Routine tap with app closed → runner at 2+, list below | DEFERRED to Task 6 |
| Foreground deep link starts the runner (`didUpdateWidget`) | Covered by widget tests; on-device tap DEFERRED to Task 6 |

## Task 3 — per-widget configuration

| Check | Result |
| --- | --- |
| APK builds with the config activity and themed providers | PASS |
| Dart gates (`flutter analyze`, `flutter test test/data`) | PASS |
| Configure theme/opacity/filter, reboot, two instances | DEFERRED to Task 6 |
| Cancel discards the instance / delete clears config | DEFERRED to Task 6 |


