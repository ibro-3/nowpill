# NowPill

[![CI](https://github.com/ibro-3/nowpill/actions/workflows/ci.yml/badge.svg)](https://github.com/ibro-3/nowpill/actions/workflows/ci.yml)

A playful **Material 3 Expressive** habit tracker. Local-first and
offline, with strict streaks, freeze tokens, reminders, heatmaps,
and stats — wrapped in smooth, spring-driven motion.

Current release: **v0.70.0** (see `CHANGELOG.md`).

<p align="center">
  <img src="doc/screenshots/today-split.png" width="30%" alt="Today — light and dark" />
  <img src="doc/screenshots/habits-split.png" width="30%" alt="Habits — light and dark" />
</p>
<p align="center">
  <img src="doc/screenshots/stats-split.png" width="30%" alt="Stats — light and dark" />
  <img src="doc/screenshots/chat-split.png" width="30%" alt="Notes to me — light and dark" />
  <img src="doc/screenshots/settings-split.png" width="30%" alt="Settings — light and dark" />
</p>

## Features

- **Today dashboard** — greeting + spring progress ring in a card; an
  **Up Next** hero card (swipe a due row to check it in, or start a guided
  **Routine Runner** when its routine has 2+ habits left) that leads with a
  reminder due now, then a stacked habit whose anchor was done today, then the
  streak most at risk; habits due → quit habits → done-today; an all-done
  celebration (ring overshoot, confetti) and one-shot streak milestones at
  7/30/100/365 days.
- **To me** — a private, offline chat with yourself: notes run oldest-first as
  trailing-aligned bubbles; swipe one end-ward to reply, or long-press for
  Reply/Copy/Delete. A reply quotes the note it answers (tap the quote to jump
  back to it). On Android and iOS the composer records voice memos that
  play inline with an on-device transcript as subtext; tap a memo's progress
  bar to seek. Tap `http`/`https` links to open them in your browser.
  Local-first, included in backups and optional folder sync; no AI or account.
- **Journal** — a standalone daily mood (1–5) and journal entry that works on
  any day, with or without a check-in; opens from Stats, syncs, backs up and
  is searchable (`/journal?date=…` deep link).
- **Search** — one reactive screen over habits, personal chat notes and daily
  journal entries; case- and accent-insensitive, tap-through to results.
- **Habits** — daily / weekdays / weekly-target / every-N-days / monthly
  schedules with optional end dates, curated icons & brand
  colors, a **List/Grid view toggle** (Grid puts one trailing-year heatmap row
  per habit on the tab itself), and a replay-derived **Habit Score** (0–100
  strength that decays on misses and rebuilds on backfill), **monthly and yearly heatmaps** (53×7 year grid alongside the month
  grid) with tap-backfill (≤30 days), streak odometer, freeze
  tokens (earned automatically, auto-consumed to bridge a missed day, refunded on
  backfill), **manual freeze mode** (opt-in per habit: choose when to spend a
  token), **measurable habits** (numeric daily goal; only 100% counts toward the
  streak, logged on Today through one amount pill with an exact-entry sheet),
  **timed goals** (a duration target that runs a persisted focus timer from
  Today, the card or the detail screen, with auto check-in at the target and a
  live ongoing notification on Android; the iOS side is `[ENV]`), a **week
  strip** with tap-to-backfill on every habit row, archive & delete from a
  dedicated **Archived habits** manager (restore or
  permanently delete), plus **drag-to-reorder**, a **sort menu** (manual / next
  due / streak / name, shared with Today) and **duplicate habit**.
- **Insights** — per-habit completion rate over 30 or 90 days, best weekday,
  and clean-day rate for quit habits; Stats adds habit-completion and
  routine-comparison rankings. Vacation-paused and frozen days are neutral.
- **Stats** — a consistency hero, weekday breakdown and year activity map,
  a **mood correlation card** (low/mid/high mood bands against completion
  rate, with a weekly trend; mood comes from check-ins or standalone daily
  journal entries), 30/90-day trend, weekly summary, streak
  leaderboard, trophy shelf, streaks at risk tonight, and a shareable year
  card (rendered PNG); habit templates/challenges and habit stacking
  ("after X") in the editor.
- **Reminders** — exact alarms on Android (graceful inexact fallback) and iOS;
  survive reboot via a boot receiver. **Done / Snooze actions** on the
  notification itself (Android background handler; iOS category sources ship).
  When a stacked habit's anchor is checked in, the child gets an immediate
  nudge and today's clock reminder is suppressed.
- **Health auto check-in** — opt-in per habit: steps, active calories, sleep,
  workout minutes or distance from Android Health Connect / Apple Health, read
  on-device only and checked in once the day's total reaches the goal (iOS
  HealthKit is `[ENV]`).
- **Home-screen widgets** — today's progress + top streak on the launcher, a
  score widget (completion % + strongest habit score), a five-week
  completion heatmap, a one-tap Check pill for the next undone habit, a
  "Today's habits" list with per-habit check pills, and a **routine launcher**
  (start a routine's runner or open its filtered list). Each instance is
  configurable (brand or system theme, background opacity, and a routine
  filter for the habit list) through a native config activity. After midnight
  a widget keeps its last numbers but dims them and shows an "as of" caption
  until the app refreshes it, all widgets are ready for the lock-screen page
  and 2× text, and their layouts are RTL-aware (directional attributes and the
  locale layout direction; placed-widget mirroring still needs a device pass).
  Android AppWidget; iOS WidgetKit sources (home + accessory
  families) included, build needs macOS.
- **Quick actions (Android)** — long-press launcher shortcuts for New habit,
  Today and Routine runner, and a Quick Settings tile that checks the next
  undone habit (or opens the app when everything is done).
- **Automation (Android)** — a broadcast (`app.nowpill.action.CHECK_HABIT`,
  extra `payload` = `check:<id>` or `checkName:<name>`) checks habits in
  through the same headless engine as the widgets; stock Tasker and similar
  apps can send it directly. Only check-in payloads are accepted.
- **Quit habits** — track what you're leaving behind without logging good days:
  pick a quit date, log relapses when they happen, and keep a "days clean"
  streak with a best-ever record. Relapses and the quit date sync and back up.
- **Routines** — group habits (Morning, Evening, …), filter the Habits tab,
  and choose which groups a vacation pauses.
- **Vacation mode** — plan date ranges in Settings and scope them to routines
  or individual habits. Paused days are neutral (no misses, no freeze spend,
  no fake streak growth), never notify, and collapse under a disclosure on
  Today.
- **First-run onboarding** — a short 3-step intro with optional starter habits
  (drink water, move, read); skip it any time, all choices editable later.
- **Weekly review** — a Stats card recapping last week's check-ins,
  comparison to the week before, best streak, and habits at risk.
- **Accessibility** — screen-reader labels on heatmap days, progress ring,
  streak/token widgets, and charts; M3 focus rings and keyboard activation on
  habit cards; tap-target and 2× text-scale regression tests for the
  primary tabs.
- **Backup & sync** — versioned JSON export/import (schema v17, imports
  v1–v17), now packaged as a **zip backup** that also carries voice-memo audio
  (restore writes the audio back and repoints memos at the current voice
  directory; older JSON backups still restore);
  spreadsheet **CSV export**, and **import** (NowPill long format, Loop's wide
  `Checkmarks.csv`, Habitify CSV, Daylio CSV journal days, HabitKit JSON —
  auto-detected from the picked file)
  with a confirm-replace-all flow; **automatic daily backups** (zip snapshots,
  last 7 kept, a health card with the newest snapshot's age/size/count and a
  Back up now action, explicit restore); **optional folder sync** on Android
  and iOS through a user-chosen folder
  (Syncthing/Dropbox/iCloud Drive transport; per-device envelope files, LWW
  merge with tombstones — no server, no account).
- **Updates** — optional GitHub release checks, once on launch or off; a
  manual "Check now" button is always available. Android downloads a verified
  APK through the system DownloadManager. No background service.
- **Bulk selection** — long-press habit cards to check in, archive, move to a
  routine, or delete several at once.
- **Undo deletes** — a deleted habit or note can be brought back with
  all of its linked data and sync tombstones cleared.
- **Week planner** — a glanceable seven-day view of habit check-ins,
  accessible from Habits; picking a day opens it on Today.
- **Adaptive layout** — M3 window-class breakpoints drive the navigation
  shell, centred width-capped content, a Settings two-pane layout, a
  multi-column habit feed on medium+ windows, charts that keep their aspect
  ratio, and a compact-bar fallback in short landscape windows. Screens read
  the parent's constraints, so they stay correct inside a pane; Stats uses a
  supporting pane for rankings on wide screens, a habit list–detail pane,
  and draggable pane dividers.
- **Deep links** — named routes for habits, settings sections and
  search queries; `nowpill://` links on Android and iOS; reminder and widget
  taps open the entity they refer to.
- **Privacy** — optional app lock using the device's own unlock method
  (biometrics/PIN/pattern) on launch and resume, plus an independent screenshot
  blocker (Android `FLAG_SECURE`, iOS capture blur).
  Both live in Settings → Privacy and are off by default.
- **Languages** — English, Spanish, Portuguese and Arabic with ICU plural
  forms, locale-aware dates/times and week start, and RTL-safe layout;
  switchable live in Settings. All four ship translated; values that are
  identical to English by design (brand, endonyms, placeholder-only strings)
  are marked in `doc/translations`. Completeness and descriptions are
  CI-gated.
- **Design** — Material 3 Expressive (`material_3_expressive` + `motor`), Nunito emphasized type scale, Material You dynamic
  color, spring-driven shape morphs on completion/selection, a slowly drifting
  and morphing ambient backdrop behind all tabs, spring-animated progress
  fills, and a reduce-motion mode (honors the OS accessibility setting).

## Platforms

Android · iOS

## Download

Prebuilt assets are attached to each tagged release on the
[Releases page](https://github.com/ibro-3/nowpill/releases):

| Asset | Use |
| --- | --- |
| `nowpill-<version>-universal.apk` | Any Android device (one file, largest) |
| `nowpill-<version>-arm64-v8a.apk` | Modern 64-bit Android |
| `nowpill-<version>-armeabi-v7a.apk` | Older 32-bit Android |

**Android** — enable *Install unknown apps* for your file manager/browser, or
run `adb install -r nowpill-<version>-arm64-v8a.apk`. Every APK is signed with
the NowPill upload key (`CN=NowPill`), certificate SHA-256:

```
1F:1E:61:6F:19:38:39:EB:B4:4A:C0:63:97:FA:56:69:94:94:14:32:C1:44:64:8F:BC:76:A5:F5:B3:35:7E:01
```

Check it with `apksigner verify --print-certs nowpill-<version>-universal.apk`.
Pick one variant and keep using it: split APKs carry a higher internal version
code than the universal one, so switching variants requires uninstalling first.

Each release includes a `SHA256SUMS` file covering all published assets — run
`sha256sum -c SHA256SUMS` next to the downloads to verify them.

## Requirements

- Flutter 3.50+ / Dart 3.14+ (uses the standalone `material_ui` package)
- Android SDK for Android builds; Xcode/macOS for iOS builds

## Run

```bash
flutter pub get
dart run build_runner build   # generated code is gitignored
flutter gen-l10n              # l10n classes are gitignored (pub get also runs it)

flutter run -d android        # Android device or emulator
```

## Test & quality gates

```bash
flutter analyze
dart format --output=none --set-exit-if-changed lib test integration_test test_driver tool
flutter test                              # unit + widget tests
flutter test tool/screenshots/capture_test.dart  # regenerate (writes doc/screenshots/1.0)
python3 tool/compose_screenshots.py        # README splits + Play phone screenshots

# Android emulator (perf suite needs --no-dds):
flutter drive --no-dds --driver=test_driver/integration_test.dart \
  --target=integration_test/perf_test.dart -d <emulator-id>
```

CI (`.github/workflows/ci.yml`) runs analyze → format → build_runner → tests,
then builds the APK, and runs the integration tests on an Android emulator.

Generated code (`*.g.dart`, `*.freezed.dart`, `*.drift.dart`) is gitignored;
regenerate with `dart run build_runner build`.

## Build

```bash
# `play` (Google Play) vs `github` (GitHub releases + self-updater) flavors:
flutter build apk --release --flavor github
flutter build appbundle --release --flavor play   # Play Store upload (signed AAB)
# iOS: flutter build ipa  (requires macOS + signing)
```

**Android release signing:** copy `android/key.properties.example` to
`android/key.properties` and point it at your upload keystore (both are
gitignored). Without it, a release build fails; CI opts into a debug-signed
release with `-PallowDebugSigning`. Debug/profile builds are unaffected.

## Architecture

```
lib/
  core/       theme (M3E tokens, Nunito, dynamic color), motion (AppMotion,
              MotionScope, shared shape-morph and press springs), router
              (go_router StatefulShellRoute), settings
  domain/     pure Dart engines: streak replay, recurrence, schedules,
              reminder planner, stats, sync merge — all unit-tested, no
              Flutter imports
  data/       Drift/SQLite db + DAOs, repositories, export/backup, auto-backup,
              notifications (incl. background action handler), folder sync,
              widget (today-summary snapshot bridge for home-screen widgets)
  features/   today / habits / stats / chat / search / settings / shell /
              planner / runner / selection / undo / lock / onboarding
```

Local-first: all data lives in Drift/SQLite. Streaks and freeze tokens are
*derived* by replaying check-in history (no mutable counters), so backfilling a
past day automatically refunds any freeze it would have consumed.

## Notes

- App ID is `app.nowpill` (Android, iOS).
- Data is stored locally. Optional folder sync (Android and iOS) keeps devices in
  step through a folder you choose — no server. A hosted sync service is not
  offered.
- Store submission materials live in `store/` (listing copy, privacy policy +
  Play data-safety answers, phone screenshots); the README images and the Play
  phone screenshots are recaptured as of v0.70 from the headless capture tool
  (`tool/screenshots/`), while the iOS App Store shots and the launcher-widget
  capture still need a device pass.
- The translator backlog is in `doc/translations/`; regenerate it with
  `python3 tool/translation_report.py` after editing an ARB.
- The iOS home-screen widget ships as WidgetKit sources + integration steps in
  `ios/NowPillWidget/` — adding the extension target requires Xcode on macOS.
- See `doc/m3e_spike_decision.md` (design-system adoption), `doc/motion_audit.md`
  (motion polish pass), and `doc/screenshots/` (visual pass).
