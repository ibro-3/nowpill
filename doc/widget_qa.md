# Widget QA evidence

Emulator: `Medium_Phone_API_37.0` (Android 17 / API 37, 1080×2400, headless).

The checklist below is the repeatable harness. Run it on a device with a
human-attended launcher; anything this environment cannot exercise is marked
`[ENV]` with the reason.

## Environment limitation (v0.60)

The widget pin flow could not be driven through adb input + uiautomator:

- The picker opens (`Widgets → Browse → NowPill`), expands to show the real
  widget preview and an `Add` button, but tapping `Add` closes the sheet
  without binding an AppWidget instance (`dumpsys appwidget` shows none).
- No `WidgetConfigActivity` launch appears in logcat after `Add`.
- Headless UI automation crashed the emulator twice along the way.

So every on-screen row below is `[ENV]` in this environment. What *was*
verified statically or through build/test is listed per task.

## Checklist (run on a real device)

Setup: `adb` at `~/Android/Sdk/platform-tools/adb`; install the debug APK; open
the app once so it pushes a snapshot; place each widget via the launcher.

For each of the five widgets (summary, habits list, score, heatmap, routine):

| # | Row | Expected |
| --- | --- | --- |
| 1 | Place the widget | Preview matches the rendered widget |
| 2 | Configure theme = brand | Mint/coral palette |
| 3 | Configure theme = system colors | Material You roles, readable on the light background |
| 4 | Configure opacity solid / translucent / transparent | Background changes; text stays readable |
| 5 | Habits list: filter = one routine | Only that routine's due habits; two instances keep different filters |
| 6 | Resize min → max | No clipped text; small size hides the streak/check row (summary) and the title (heatmap) |
| 7 | 2× font (`adb shell settings put system font_scale 2.0`) | No overflow; score percent shrinks instead of clipping |
| 8 | Vacation day | Habit absent from progress, matching Today |
| 9 | Habit end date passed | Habit absent |
| 10 | Archived/deleted habit | Row disappears after the next snapshot |
| 11 | Rapid double tap on a check pill | Exactly one check-in |
| 12 | Check in with the app closed | Headless engine applies it; widget updates |
| 13 | Routine row tap, 2+ left | Runner opens for that routine |
| 14 | Routine row tap, <2 left | Filtered habit list for that routine |
| 15 | Same deep link while the app is open on Today | `didUpdateWidget` starts the runner |
| 16 | Change the device date across midnight | Widget dims and shows "As of HH:mm" |
| 17 | Pre-v4 snapshot (`dateKey` empty) | "Open NowPill to refresh", no epoch timestamp |
| 18 | Reboot | Midnight alarm reschedules (`dumpsys alarm`) |
| 19 | Update the app over itself | `MY_PACKAGE_REPLACED` reschedules |
| 20 | Lock-screen glanceable page | Widgets listed and readable at ~4×3 |
| 21 | Delete the widget | Its config is gone (`nowpill_widget_config`) |

RTL is not in the matrix: the native widget layouts are LTR by design until a
dedicated RTL review.

## Evidence log

### Task 1 — snapshot v4 + freshness

| Check | Result |
| --- | --- |
| APK builds with the new Kotlin (assembleGithubDebug) | PASS |
| Widget providers registered (dumpsys appwidget) | PASS — 4 providers, `widgetCategory=1` |
| Dart widget tests (snapshot v2/v3/v4, action) | PASS — 28 tests |
| App writes the v4 snapshot to prefs | PASS — `dateKey`, `updatedAtMillis`, `habits`, `recentDays`, `routines` present |
| Midnight date change → dim + "as of" caption | `[ENV]` — see environment limitation |
| Reboot → alarm reschedules | `[ENV]` |
| App update → `MY_PACKAGE_REPLACED` reschedules | `[ENV]` |

### Task 2 — routine launcher widget

| Check | Result |
| --- | --- |
| APK builds with the routine provider | PASS |
| Dart navigation tests (parser + Today handoff + snapshot v4) | PASS — 37 tests |
| Routine tap with app closed → runner at 2+, list below | `[ENV]` |
| Foreground deep link starts the runner (`didUpdateWidget`) | Covered by widget tests; on-device `[ENV]` |

### Task 3 — per-widget configuration

| Check | Result |
| --- | --- |
| APK builds with the config activity and themed providers | PASS |
| Config activity registered for `APPWIDGET_CONFIGURE` (dumpsys package) | PASS |
| Dart gates (`flutter analyze`, `flutter test test/data`) | PASS |
| Configure theme/opacity/filter, reboot, two instances | `[ENV]` |
| Cancel discards the instance / delete clears config | `[ENV]` |

### Task 4 — polish, responsive layouts, lock-screen readiness

Static audit (code-level):

| Finding | Fix |
| --- | --- |
| Score percent could clip at 2× text | `autoSizeTextType=uniform` (18–32sp) + `maxLines=1` |
| Titles/subtitles could overflow at 2× | `maxLines=1` + `ellipsize=end` on every label; pill `maxLines=1` |
| Short widget heights | `onAppWidgetOptionsChanged` hides the streak/check row (summary) and title (heatmap) below 130dp |
| Widgets might not reach the lock-screen page on older launchers | `widgetCategory="home_screen|keyguard"` on all five info XMLs (never `not_keyguard`) |
| Double check-in from rapid pill taps | Confirmed already guarded: `unique(habitId, date)` + idempotent check-in, covered by `widget_action_test.dart` "classic check-in is idempotent" |
| End-date habits still due | New regression: a habit past its end date is not in the snapshot |

| Emulator check | Result |
| --- | --- |
| Resize min–max, 2× font, vacation, archived/deleted, empty snapshot | `[ENV]` |
| Lock-screen glanceable page | `[ENV]` |

### Task 6 — harness

| Check | Result |
| --- | --- |
| `flutter analyze` + format (touched files) | PASS |
| Full Dart suite | PASS |
| Checklist documented and repeatable | PASS (above) |
| Interactive matrix executed | `[ENV]` — environment limitation |
