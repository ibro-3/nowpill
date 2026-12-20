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
