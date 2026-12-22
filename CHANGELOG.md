# Changelog

## v0.70.0 — 2026-12-22

NowPill 0.70 is the daily-loop depth release: timed habits run a persisted
focus timer with a live notification, Stats reads mood against completion,
stacking nudges the moment its anchor is done, Up Next ranks by what actually
matters now, and health auto check-in learns sleep, workout minutes and
distance. Home-screen widgets become RTL-aware, backups become zip files that
carry voice-memo audio, and the M3E 1.2.5 / motor 2.0 retest, a dependency
refresh, the accessibility sweep and the folded-in UI train ride along. Still
local-first and offline.

### Features
- **Timer habits** (schema v16) — a habit's daily goal can be timed: the
  target becomes a duration in minutes and a focus timer runs from Today, the
  habit card and the detail screen. The session is persisted (it survives
  navigation and an app kill) and mirrored by an ongoing notification with
  Pause/Finish actions plus a target-time alarm with Done. At the target the
  habit checks itself in; finishing early asks first and logs the elapsed
  minutes. A finished session writes exactly one check-in, on its start day
  and never above the target, and an unfinished previous-day session is
  discarded. The actions also work from the background isolate. iOS has no
  ongoing notification (it schedules the target alarm only) and is `[ENV]`.
- **Mood correlation card** — Stats now shows how mood lines up with
  completion: mood days in low (1–2), mid (3) and high (4–5) bands, each with
  its done/due rate, plus a weekly mood sparkline and the mood-day count. Under
  five mood days it says there is not enough yet, and the caption states that
  mood is only recorded on check-in days.
- **Stacking nudges** — when a stacked habit's anchor is checked in, the child
  gets an immediate nudge naming both habits (from the UI or the background
  action handler) and its clock reminder is suppressed for the rest of that
  day. One nudge per habit per day, cycles included.
- **Up Next precedence** — the Today hero now leads with a reminder that is
  due now, then a stacked habit whose anchor was done today, then the streak
  most at risk, then the user's sort order. The widget snapshot keeps its
  first-unchecked rule.
- **Health metrics** — health auto check-in adds sleep (last night's hours,
  measured across midnight), workout minutes and distance (km) to steps and
  active calories, read on-device from Health Connect / Apple Health with the
  matching permissions. iOS HealthKit remains `[ENV]`.
- **RTL-aware home-screen widgets** — the app declares RTL support, every
  widget layout root follows the locale direction, Kotlin-set text aligns to
  the view start and the summary progress bar mirrors. The config activity and
  widget previews were reviewed in Arabic; placed-widget rows stay `[ENV]`
  until the launcher pin flow can bind an instance.
- **Zip backups with audio** — backups are zip files holding `backup.json`
  plus the referenced voice memos under `voice/`; restore writes the audio
  back and repoints each note at the current voice directory. Old JSON backups
  still restore, auto-backup prunes across both extensions, and entries are
  sanitized to `backup.json` or `voice/<basename>` before anything is written.
- **Folded-in UI train** (committed before this cycle, first released here) —
  grouped Settings appearance rows with full-screen theme and language pickers
  (and the editor's previewing icon/colour pickers), a tighter Today header
  with the date merged into the greeting, a habit week strip with
  tap-to-backfill in every row, and the Stats consistency hero, weekday
  breakdown and year activity map.

### Changed
- **M3E 1.2.5 and motor 2.0.0** — the retest landed green, so the pin moves to
  `material_3_expressive` 1.2.5 and `motor` ^2.0.0 (no revert). The removed
  `emphasis` colour roles had no production use, and the two one-shot
  sequences (check-pill spin, nav icon wiggle) migrated from the deprecated
  `SequenceMotionController` to `TrackController` with the same motion tokens.
- **Dependencies** — eleven packages refreshed within their constraints (one
  minor, the rest patches); `cupertino_icons` 2.0.0, `cross_file` 0.4.1 (out of
  its ^0.3 constraint) and `equatable` 3.0.0 were deliberately held back.
- **Screenshots and store assets** — the README splits (Today, Habits, Stats,
  Chat, Settings) and 8 Play phone screenshots are recaptured from the headless
  capture tool; the iOS App Store shots and the launcher-widget capture still
  need a device pass.
- **Accessibility and localization** — seven new a11y cases cover the v0.70
  surfaces (timer sheet including RTL and 48dp targets, mood card including
  RTL, health rows and the timed switch, the zip restore dialog, and the
  stack-nudge text in all four locales); the mood trend became width-adaptive
  and its bands get their own semantics nodes. Every locale has 0 real pending
  translations.

### Fixed
- **Salvaged worktree fixes** (`ad40a09` triage) — sync comparisons ignore
  device-private ids (no false conflicts, no needless child-row rewrites), and
  the habit editor clears a stacking trigger it no longer offers when saving.
- **Sleep across midnight** — the sleep window runs from yesterday 18:00 to
  now and each sample is clipped to the window, so the pre-midnight part counts
  and a workout crossing midnight only counts today's part.
- **Restored memo audio** — a restored note's `audioPath` is repointed at this
  device's voice directory, so memos play after an install whose container
  path changed; a memo whose file is missing keeps its transcript.
- **Timer overtime** — a session that sleeps past its target logs at most the
  target (from the ticker, reconcile, the foreground Finish action and the
  Done alarm), never hours of unobserved wall time.

### Under the hood
- **Worktree triage** — the `ad40a09` review wave was triaged behavior by
  behavior: two fixes ported, five already fixed on main (two of them now
  pinned by adapted regression tests), three stale because their APIs were
  rewritten, and one known gap recorded (share-card image disposal). The table
  is in the plan.
- **Schema v16 / export v16** — one `timed` flag on habits; backups v1–v16
  still import (a missing or merged-null flag reads false), and one
  `kSchemaVersion` feeds the database, the export and the merged sync
  envelope.
- **Performance** — all five perf scenarios are under the 32ms p90 build
  budget (worst p90 14.86ms), a release cold start has a 311 ms median, and
  the Today path stays at 8 SELECTs for both 2 and 6 habits (no N+1). The
  release-gate run (`flutter drive`, Android 17 emulator, 32 ms p90 budget):

  | Scenario | Avg build | p90 build | p99 build | Worst build | p90 raster | Result |
  | --- | --- | --- | --- | --- | --- | --- |
  | celebration_perf | 6.292 | 7.183 | 11.505 | 98.725 | 0.001 | PASS |
  | heatmap_perf | 9.713 | 14.662 | 127.984 | 272.615 | 0.001 | PASS |
  | shared_axis_switch_perf | 6.486 | 7.747 | 25.452 | 65.664 | 0.0 | PASS |
  | container_transform_perf | 7.846 | 14.86 | 77.848 | 118.651 | 0.001 | PASS |
  | chart_draw_on_perf | 7.558 | 9.646 | 74.283 | 191.512 | 0.001 | PASS |

  The p99/worst outliers are one-time route/first-build costs, not
  animation-loop work.
- The full suite is 1182 tests; `flutter analyze` is clean.

### Release
- Version 0.70.0+32 (versionCode 32).
- Verified locally: `flutter analyze` (no issues), the full test suite (1182
  tests), Android debug and debug-signed release APK builds, and the perf
  suite on an Android 17 emulator (all five scenarios within the 32ms p90
  budget, worst p90 14.86ms).
- Not verified here: iOS builds, timer notifications, HealthKit metrics and
  WidgetKit RTL (no Mac), and the interactive launcher-widget capture (the
  headless pin flow cannot bind a widget instance).

## v0.60.0 — 2026-12-17

NowPill 0.60 is the widget release: widgets stop lying after midnight, every
widget instance gets its own theme, opacity and (for the habit list) routine
filter, a routine launcher joins the family, all widgets are ready for the
lock-screen page and 2× text, and the iOS WidgetKit sources follow the v4
snapshot. The same cycle translates the native widget strings, recaptures the
Today/Habits/Stats screenshots, expands the hosted-sync spec, and extends the
accessibility and data-hardening suites. Still local-first and offline.

### Features
- **Widget freshness** — a native midnight alarm re-renders widgets from the
  cached snapshot, which then dims its numbers and shows an "as of HH:mm"
  caption (or "Open NowPill to refresh" for a pre-v4 snapshot) instead of
  showing yesterday's data as live. The alarm reschedules itself and is
  revived on reboot, date/time/zone changes and app updates; it needs no
  exact-alarm permission. The habits-list rows dim with the host.
- **Per-widget options** — a native config activity on placement lets each
  instance choose theme (NowPill brand or system colors), background opacity
  (solid/translucent/transparent) and, for the habit list, a routine filter.
  Options are per instance, survive reboot and launcher restore, and are
  dropped when the widget is deleted.
- **Routine launcher widget** — one row per routine with remaining/total for
  today. Tapping starts that routine's runner when two or more habits are
  left, otherwise opens that routine's filtered habit list; an unknown routine
  opens Today.
- **Lock-screen readiness** — every widget declares the keyguard category
  (and never opts out), and layouts hold at the glanceable page's ~4×3 size.
  On iOS the WidgetKit sources add accessory circular (progress ring) and
  rectangular (next habit + streak) families.

### Changed
- **Widget snapshot v4** — routine rows and per-habit routine ids; timestamp
  is part of change detection so a freshness-only push is not skipped. Older
  snapshots keep parsing with defaults.
- **iOS sources (unverified)** — the Runner now handles the widget channel
  (App Group write + timeline reload) and the widget decodes the full v4
  contract. Building the extension still needs macOS.
- **M3E sweep** — the two remaining ad-hoc chat scroll curves are tokenized
  (`M3EMotion.medium1` / `M3EMotion.standard`, same 250ms); the v0.60 section
  is recorded in `doc/motion_audit.md`.
- **Translations** — the ARB backlog is at zero real pending (the remaining
  rows are intentional English-identical values); the native widget,
  shortcut and tile strings are now translated into Spanish, Portuguese and
  Arabic.
- **Screenshots** — Today, Habits and Stats are recaptured from the current
  UI. Chat/Settings and the store screenshots still predate v0.50.
- **Hosted sync** — `docs/superpowers/specs/2026-12-17-hosted-sync-spec.md`
  expands the design note into a full spec (key hierarchy, API contract,
  threat model, retention). No code.

### Under the hood
- The widget QA harness is `doc/widget_qa.md`: the interactive matrix is
  marked `[ENV]` because the launcher pin flow cannot be driven headlessly;
  build, provider registration, snapshot writing and the receiver/activity
  registration are verified.
- Accessibility coverage now includes the runner, planner, archived manager
  and the selection action bar at 320dp / 2× text; no overflow fixes were
  needed.
- Data hardening: the existing v1–v15 matrix and corrupt-input suite were
  audited; one missing case was added (a wrong-typed routine field is
  rejected without touching the database).

### Release
- Version 0.60.0+31 (versionCode 31).
- Verified locally: `flutter analyze` (no issues), the full test suite (1002
  tests), a debug Android APK build, and the integration perf suite on an
  Android 17 emulator (all scenarios within the 32ms p90 budget: shared-axis
  p90 6.6ms, container transform p90 10.8ms, chart draw-on p90 8.5ms). The
  widget providers, config activity and refresh receiver are registered on
  the emulator.
- Not verified here: the interactive widget matrix on a device (the headless
  launcher pin flow cannot bind a widget instance), iOS builds (no macOS), and
  the store screenshot recapture.

## v0.55.0 — 2026-12-16

NowPill 0.55 is a cleanup release: the chat stream loads lazily from a paged
query, atMost habits render correctly on the heatmaps and weekly replays,
streaks and "paused today" roll over at midnight, DST no longer shifts the
health query window or the chat day labels, the sync and export schema mirrors
are guarded by a parity test, Android release builds never silently ship
debug-signed, the M3E sweep fixes app-bar action overload, nested card
actions, planner touch targets and missing semantics, eight unused
dependencies are gone, and the docs and store copy match the habit-only
Android/iOS app. Still local-first and offline.

### Fixed
- **atMost habits everywhere** — `goalMode` now reaches the heatmap day
  states, the year grid and the weekly-target replays: an under-limit
  check-in is a success, an over-limit day a miss, and an unlogged elapsed
  day stays clean, matching the streak engine.
- **Scoped vacations in reminders and widgets** — two of the three row
  mappings dropped the vacation period uuid, so a vacation scoped to a habit
  or routine never paused anything there. One shared mapping now.
- **Midnight rollover** — a shared `nowProvider` ticks at local midnight and
  the cached habit/stats providers watch it, so streaks, "paused today" and
  the chat day labels no longer freeze on yesterday.
- **DST day windows** — the health query window and the chat "Yesterday"
  heading use calendar arithmetic instead of a 24-hour `Duration`.
- **Runner handoff and quit streaks** (post-0.50) — the runner hands off
  between steps correctly, and duplicating a quit habit starts a fresh quit
  streak instead of inheriting the source's.

### Changed
- **Chat history is paged** — the notes DAO takes a limit with a stable
  `(createdAt, id)` order, the mounted history grows by 50 when you scroll to
  the oldest loaded note (keeping your place), and the stream renders through
  `ListView.builder` instead of building every bubble.
- **M3E conformance sweep** — app bars no longer force a transparent color
  (the scrolled surface state works again); Habits and Stats keep at most two
  actions with the rest in an overflow menu; habit, Up Next and Today cards are
  containers now (the content region navigates, pills and buttons stay their
  own actions); planner day cells are full-cell 48dp-high targets that scale
  their numeral down at 2× text, with prev/next month buttons; the amount field
  is labelled; year cells, planner days and the voice seek expose semantics
  actions; the odometer and timer use tabular figures; the runner body
  scrolls; dialog confirms are text buttons.
- **Android** — Health Connect is declared in package visibility, the
  `INTERNET` permission moved to the `github` flavor, release builds fail
  without the upload keystore instead of silently debug-signing
  (`-PallowDebugSigning` opts in), two Maven dependencies were bumped, and
  the vendored screen_guard plugin no longer applies its own AGP.
- **Dependencies** — seven unused direct packages removed (freezed,
  json_serializable, freezed_annotation, json_annotation, material_new_shapes,
  dynamic_color, crypto, cupertino_icons is kept for the iOS Cupertino font),
  and the remainder upgraded within constraints. `material_3_expressive` stays
  pinned at 1.2.3 (the 1.2.5/motor 2.x retest is a separate branch).
- **Cleanup** — the web conditional files, `AppResponsiveList` and seven other
  unreferenced symbols are gone, web-era comments are reworded, and settings
  rows/cards, section labels, sheet-width checks, the confetti palette, the
  entrance painter, the habit schedule mapping, vacation row views and the
  background database open are each one shared implementation.
- **Errors are logged, not swallowed** — provider errors keep their empty
  fallback but reach the diagnostics log, notification cancel failures are
  recorded, and post-await `setState` calls are mounted-guarded.
- **Localization** — 28 unused ARB keys removed, the English-fallback guard
  covers all three non-English locales, and values that are identical to
  English by design are marked in `doc/translations`.
- **Docs and store copy** — README, CHANGELOG history, store listing, privacy
  policy, play-store doc and the m3e spike decision match the current app;
  shipped and superseded plans are marked. The screenshots still predate
  v0.50 and need recapturing.

### Under the hood
- New parity test: every `kSyncRowKeys` column set equals the Drift schema and
  `kExportSchemaVersion` equals `AppDatabase.schemaVersion`; the merge and the
  sync coordinator share one canonical row encoder.
- Test quality: the query-count test proves its setup issued queries, the perf
  budget fails when a device run reports no timings, package-only tests were
  removed, midnight-flaky date asserts capture the day once, and mood-dialog
  return values plus heatmap semantics have direct tests.
- CI: the release publish job tolerates a missing signing key, every job has a
  timeout, the e2e job uses the same Java action and Gradle cache, perf and
  device-screenshot suites are tagged manual-only, and line coverage has a 69%
  floor (measured 69.9%).
- Repo: MIT `LICENSE`, package repository metadata, the web platform entry
  removed, local retro tags for 0.30–0.50, and the merged stale branches
  deleted.

### Release
- Version 0.55.0+30 (versionCode 30).
- Verified locally: `flutter analyze` (no issues), the full test suite (985
  tests), the domain and feature suites under `TZ=America/New_York` (586
  tests), and a debug Android APK build.
- Not run here: the integration and perf suites on an Android emulator (none
  in this environment); iOS cannot be built on Linux.


## v0.50.0 — 2026-12-15

NowPill 0.50: the web target is retired, habits can be reordered, sorted,
duplicated and bulk-archived or moved between routines, Android gains launcher
shortcuts and a Quick Settings tile, Settings gets a backup health card, an
M3E polish sweep and a DST streak fix land, and a hosted-sync design note
plans the future. Still local-first and offline.

### Features
- **Habit library QoL** — drag habits into your own order (persisted through
  the existing `sortOrder`), a sort menu (manual / next due / streak / name)
  shared by Habits and Today, duplicate a habit (configuration only, no
  history), and bulk archive or move-to-routine from the multi-select bar.
- **Android quick actions** — long-press launcher shortcuts for New habit,
  Today and Routine runner, plus a Quick Settings tile that checks the next
  undone habit through the same path as the home-screen widgets (works with
  the app closed) or opens the app when everything is done.
- **Backup health card** — Settings → Data now shows the newest automatic
  backup's age, the combined size and the snapshot count, with a Back up now
  action next to the existing restore list.

### Fixed
- **Streaks across DST** — `startOfWeek` subtracted a `Duration`, which slips to
  23:00 of the previous day when a week spans a daylight-saving change
  (proven with a Sunday-start week over US spring-forward). Week starts, habit
  scores, weekly-target streaks, vacation weeks and the month/year heatmap
  grids now use calendar arithmetic.

### Changed
- **The web target is retired** — the `web/` runner, the Chromium File System
  Access folder sync, web notification fallbacks, the web update/lock/privacy
  branches, web-only dependencies and the CI web build are gone. NowPill now
  targets Android and iOS; folder sync runs on Android through SAF.
- **M3E polish sweep** — the template challenge badge uses `AppShape.pill`
  instead of a literal radius, the backup health row stacks above 1.3× text,
  and a re-run of the motion audit records the v0.50 surfaces (see
  `doc/motion_audit.md`).
- **Translations and accessibility** — the pending translator backlog shrank
  (es `freezeAuto`, pt `insightTitle`), and a 320dp / 2× text regression now
  covers the To me tab.
- **Hosted sync design note** — `docs/superpowers/specs/2026-12-15-hosted-sync-design.md`
  records the account model, self-hostable server shape, encryption plan and
  phased path for a future optional hosted sync. No code.

### Under the hood
- One pure `compareHabitOrder` in `lib/domain/habit_ordering.dart` orders both
  the Habits feed and Today; Today keeps its unchecked-first grouping and
  sorts within each group.
- New regressions: sort persistence and reorder writes, duplicate isolation,
  bulk archive/move, 2× layout for the sort menu and bulk bar, chat laziness
  with 200 notes, and the DST week start (run under `TZ=America/New_York` to
  exercise the transition).
- A 200-note chat guard confirms the sliver list mounts only visible bubbles.

### Release
- Version 0.50.0+29 (versionCode 29).
- Verified locally: `flutter analyze` (no issues), the full test suite (959
  tests), a debug Android APK build, and the perf suite on an Android emulator
  (all five scenarios within the 32ms p90 budget).


## v0.45.0 — 2026-12-12

NowPill 0.45: a polish release that closes the residual chat and voice-memo
races from the 0.30/0.40 reviews, makes memo playback trustworthy (real
durations and seeking on one serialized player), de-duplicates the Today
ambient loops and amount formatter, and pins more sync, icon and planner
coverage. Still local-first and offline.

### Fixed
- **Discarding a draft while Send is in flight** no longer deletes the audio
  file of the note being saved; the draft clears itself once the insert
  settles, and a second Send tap cannot insert the same memo twice.
- **Leaving "To me" mid-recording** now stops the recorder: the shell keeps
  the branch alive, so the screen listens for its ticker mode going offstage
  and cancels instead of leaving a hot mic.
- **The transcriber race** is generation-guarded: a Stop or Cancel while
  `initialize()` is still pending can no longer start listening afterwards.
- **Voice-memo playback** is reliable: player commands run through one queue
  (overlapping taps end on the last requested memo), inactive memos show
  their probed duration instead of a false `0:00` (`--:--` until known), and
  tapping a memo's progress bar seeks within it on a 48dp target.

### Changed
- **Reply and quote polish** — the long-press sheet is titled "Note actions"
  rather than the note body, tapping a quote whose parent bubble is off
  screen opens a preview of the original instead of doing nothing, bubble
  keys are pruned as notes leave the stream, an inert quote no longer
  announces an open action, the cancel-reply button has a semantic label,
  and the mic asks before replacing a pending voice draft.
- **One ambient loop, one amount formatter** — `SlowSpin` and `FlamePulse`
  now share a single `AmbientLoop` (which also fixes a pending-token race
  that could keep a ticker alive under reduced motion), measurable amounts
  format through one shared helper, and the amount entry sheet shows the
  habit name once: in the body on phones, in the title on side sheets.

### Under the hood
- Coverage now pins chat reply fields (`parentUuid`/`audioPath`/`transcript`)
  through an envelope merge, icon-key uniqueness and labels, and the planner
  action's 48dp target.
- Voice playback tests run against a scriptable `AudioEngine` seam instead of
  a platform channel, covering overlapping toggles, probed durations and
  seeking.

### Release
- Version 0.45.0+28 (versionCode 28).
- Verified locally: `flutter analyze` (no issues), the full test suite, and a
  debug Android build (`flutter build apk --debug --flavor github`).

## v0.40.0 — 2026-12-11

NowPill 0.40: a leaner Today, a planner that lives with the habit library,
a "To me" chat with swipe-to-reply, Copy and voice memos that transcribe
themselves on device, and one fewer platform to maintain. Still local-first
and offline.

### Features
- **Voice memos in "To me"** — on Android and iOS the composer records a
  memo, sends it with an on-device speech-to-text transcript as subtext, and
  plays it back inline. The memo always saves; the transcript is best-effort
  (the recognizer can be unavailable or contend for the microphone), and the
  audio file stays on the device.
- **Faster chat actions** — swipe a bubble end-ward to reply (it springs back
  into the stream), and long-press for Reply / Copy / Delete. Copy puts the
  note on the clipboard and confirms with a snackbar.

### Changed
- **Today loses the week strip** — the swipeable week carousel and its
  calendar action are gone; Today stays focused on the current day.
- **The planner moves to Habits** — the seven-day planner is now opened from
  the Habits tab instead of Today.
- **Linux desktop is retired** — NowPill targets Android, iOS and web. The
  `linux/` runner and the Linux branches of notifications, folder sync,
  updates and device lock were removed.

### Under the hood
- Schema v15 and export v15 add `ChatNotes.audioPath` and `transcript`;
  imports still accept v1–v15, and folder sync carries both fields (audio
  bytes stay device-local, so a restored note keeps its text and loses its
  sound).
- CI runs the integration tests on an Android emulator instead of a headless
  Linux host, and the release workflow no longer builds the Linux tarball.

### Release
- Version 0.40.0+27 (versionCode 27).
- Verified locally: `flutter analyze` (no issues), the full test suite (909
  tests), and a debug Android build
  (`flutter build apk --debug --flavor github`).

## v0.30.0 — 2026-12-11

NowPill 0.30: a quieter Today, read-only browsing of other days, a rebuilt
measurable row, a larger icon set, and a chat-style "To me" with replies.
Still local-first and offline.

### Features
- **Amount pill for measurable habits** — the Today row's amount bar and
  stepper are now one pill: tap adds a unit (tap again when complete clears
  the day), long-press opens an exact-entry sheet, and screen-reader actions
  add, remove or edit. The pill states its progress in its fill and label and
  keeps a 48dp target.
- **Ambient motion on completed habits** — a checked habit's cookie spins
  slowly and its streak flame pulses gently; both freeze under reduced motion.
- **16 more habit icons** — shower, meds, journal, study, language, bike,
  swim, stretch, cook, tidy, money, pet, work, kindness, coffee and connect,
  labelled in all four languages.
- **To me as a chat** — notes run oldest-first as trailing-aligned bubbles
  beside the composer. Long-press a bubble for Reply/Delete; replies quote
  their parent (tap the quote to jump to it and flash it), and the stream
  auto-scrolls to the newest note (jumps under reduced motion).

### Changed
- **Today drops the redundant "Habits" heading** — the timeline sections and
  done-today rows already label themselves.
- **"Unrouted" retired** — routine-less habits render as plain rows; the
  filter chip, editor chip, stats routine comparison and routine-delete copy
  no longer name an Unrouted bucket. Tapping a selected routine chip in the
  editor deselects it.

### Fixed
- **Other days are read-only on Today** — browsing yesterday or tomorrow no
  longer offers check, uncheck, skip, relapse or amount controls; returning
  to today restores them. Habit-detail heatmap backfill is unchanged.

### Under the hood
- Schema v14 and export v14 add `ChatNotes.parentUuid`; imports still accept
  v1–v14, and folder sync carries the new field.
- Tests cover the amount pill and entry sheet (including 2× text), ambient
  loops under reduced motion, the new icon keys, chronological chat order,
  quoted replies, and the read-only day gate.

### Release
- Version 0.30.0+26 (versionCode 26).
- Verified locally: `flutter analyze` (no issues), the full test suite (885
  tests), and a debug Android build
  (`flutter build apk --debug --flavor github`).

## v0.20.0 — 2026-12-11

NowPill 0.20: a coherent identity, a ritualised daily loop, choreographed
motion, and a full release-hardening pass. Still local-first and offline — no
account, server, social feed or subscription.

### Features
- **NowPill identity** — new identity tokens give the app its own signature:
  the pill motif for icon and label crops, day-part accents resolved from M3
  roles (morning amber, afternoon mint, evening coral, anytime mint) and a
  shared `SectionHeader` across Today, Habits and Stats. Every accent is
  contrast-corrected against the surface, clearing 3:1 in light and dark.
- **Voice and microcopy** — a voice-and-tone guide (warm, second person,
  never nagging) rewrites the empty states and greetings, with localized
  greeting keys for every day part.
- **Today timeline** — the day is grouped into Morning / Afternoon / Evening /
  Anytime sections by reminder time under the Up Next card, each with a
  header, count and staggered entrance; done habits stay collapsed below.
- **Evening wrap-up** — from 20:00, Today offers a calm once-a-day wrap-up:
  done/total, the streak most at risk, a one-line note saved to "To me" and a
  tomorrow preview. It re-checks on resume and Today re-selection and can be
  turned off in Settings → Daily ritual.
- **Milestone ceremony** — 365 days joins 7/30/100 as a milestone, and every
  milestone now gets the second hero moment: a badge morph, ring bloom and
  confetti, dismissible by button, scrim or Escape, and static under reduced
  motion.
- **Motion choreography** — shared-axis tab transitions, a container
  transform from habit card into detail (with a clean fade fallback when the
  card is off-screen, reduced motion is on, or the detail is deep-linked),
  spring page transitions (Android predictive-back fallback documented), one
  reusable rolling number for every count, and spring draw-on for the Stats
  charts.
- **Haptic choreography** — check-ins, milestones and selection are
  choreographed through one haptics service with its own Settings switch,
  independent of the motion preference and a no-op in tests.
- **One illustration language** — `SoulIllustration` composes the brand's M3
  shape family into a slow orbital empty-state illustration used by Habits,
  Stats, Search and To me; it excludes itself from semantics and freezes
  under reduced motion.
- **Onboarding intent step** — "What do you want more of?" (Calm / Energy /
  Focus) seeds the matching template pack before the starter habits, with
  Skip keeping the habits already chosen.
- **What's new and help center** — Settings gains a What's new sheet (shown
  once per version) and an offline six-entry Help center.
- **Local diagnostics** — an in-memory, 50-entry error log records framework
  and platform errors and can be exported or cleared from Settings. It is
  never persisted and never sent anywhere.

### Changed
- **One canonical home per feature** — Today owns the daily loop, planner and
  search; Habits owns the library, templates and the archived manager; Stats
  owns growth; To me owns the journal. The expanded rail's secondary section
  shrinks to Search, and `/habits/archived` resolves to its own route instead
  of being shadowed by `/habits/:id`.
- **Portuguese and Arabic are complete** — every remaining English fallback
  was translated (including Arabic ICU plural categories), so all four
  locales ship fully translated.
- **48dp icon targets** — every app-owned icon-only action goes through
  `AppIconButton`, filling a 48×48dp box and merging its tooltip into the
  tappable semantics node.

### Fixed
- **Pre-v3 backup import** — v1/v2 payloads containing check-ins or freezes
  failed to decode because child rows kept colliding uuids; they now receive
  fresh uuids, matching the documented pre-v3 contract.
- **Evening wrap-up timing** — the ritual is re-checked on app resume and
  when Today is re-selected, so it neither misses nor double-fires.
- **Container transform** — flight origin and M3 route timing corrected.
- **Page transitions** — the transition settles early on pop instead of
  running the full spring.
- **App-bar actions** — the icon actions painted a 40dp gesture face inside
  their 48dp slot with the tooltip on a non-tappable semantics node; the slot
  is now filled and the label merged.

### Under the hood
- Motion QA: perf scenarios for the four new primitives plus interrupt and
  reduced-motion coverage; all scenarios stay under the 32ms p90 budget.
- Data hardening: one import fixture per backup schema version v1–v13,
  corrupt-input and round-trip/idempotency backups, and sync merge cases
  (LWW tie, tombstone vs newer edit, re-apply idempotency).
- Accessibility sweep: 14 new tests over the 0.20 surfaces at 320dp / 2× text
  in both directions, covering semantics, tap targets and role-pair contrast.
- Performance: the Today path's per-habit stream fan-out (5 + 4N SELECTs) is
  batched into 8 shared queries regardless of habit count, and the ambient
  clock now obeys `TickerMode`, so off-tab decorative motion stops scheduling
  frames.
- New `docs/voice-and-tone.md`, an expanded `doc/motion_audit.md`, and an
  empty translation backlog.
- Store materials: refreshed Play listing and privacy policy, 12 new 0.20
  screenshots, aligned PWA manifest/index metadata, and a 360×480 minimum
  window for the Linux desktop.

### Release
- Version 0.20.0+25 (versionCode 25).
- Verified locally: `flutter analyze`, format check, the full test suite, and
  release builds for web, Linux and the Android `github`/`play` flavors. CI
  runs the same gates plus headless Linux e2e; the tag workflow publishes
  signed APKs and the Linux tarball. Health Connect and the iOS widget views
  remain device/macOS-gated.

## v0.17.0 — 2026-12-09

Habit Score, the Habits grid view, the Up Next card with swipe check-in and
the Routine Runner, schema v10 (timestamps, mood, skip-days) and v11
(schedules, at-most goals, end dates), plus CSV import/export, template
packs, habit stacking and the share card.

### Features
- **Habit Score** — a 0–100 strength score per habit, replayed from check-in
  history (never stored), so backfilling a missed day rebuilds it. Completions
  move it toward 100, elapsed misses decay it; paused and frozen days are
  neutral, weekly-target habits score per week, and quit habits gain on clean
  days and drop on a relapse. Inspired by Loop Habit Tracker.
- **Grid view** — the Habits tab gains a List/Grid toggle. Grid shows one
  trailing-year heatmap row per habit with streak and score, springing in as
  a cascade; grouped by routine exactly like the list. Bulk selection stays
  in list mode.
- **Up Next + swipe + Routine Runner (Phase 1b)** — Today gains an Up Next
  hero card naming the next habit still to do (with its reminder time);
  due rows can be swipe-checked (measurable rows complete their goal);
  when the next habit's routine has 2+ habits remaining, the card offers a
  guided one-at-a-time Runner with Done/Skip steps and a calm finish state.
  All motion rides the existing spring tokens and flattens under reduced
  motion.
- **Schema v10 — timestamps, mood, skip-days (Phase 2a)** — check-ins now
  record when they were done (same-day only; backfills stay timeless) and an
  optional 1–5 mood (long-press a checked Today tile). Days can be skipped
  explicitly (swipe-left on Today, or the missed-day dialog): skipped days
  are neutral like vacation days in streaks, score and insights. Habit
  Insights gain a usual-completion-time row, average mood, and a
  "Remind me then" suggestion that sets a reminder at the usual hour.
  Backup/export schema v10 (imports v1–v10); folder sync carries the new
  fields and the skips table.
- **Schedules & goals (Phase 2b, schema v11)** — habits can repeat every
  N days (anchored at creation) or on a day of the month, and can carry an
  inclusive end date after which they are never due. Measurable habits gain
  an at-most goal mode for cut-down targets: elapsed unlogged days count as
  met, over-limit days as misses. Stats surfaces streaks "at risk tonight"
  (due, not done, well past the usual hour), and habit Insights name the
  completion partner whose days most lift this habit. Backup/export schema
  v11 (imports v1–v11).
- **CSV, templates, stacking, share card (Phase 2c, schema v12)** — export
  check-ins as spreadsheet CSV and import CSV back (NowPill long format or
  Loop's wide `Checkmarks.csv`; habits are created or reused by name and
  re-import is idempotent). Template packs (Morning calm, a 28-day Move
  more challenge, Evening wind-down) apply a routine + habits in one tap
  from the Habits app bar. Stats gains a trophy shelf for earned streak
  milestones and a shareable year card (locally rendered PNG, shared via
  the platform sheet — no account). Habits can be stacked ("after X, do
  Y"): the Runner orders predecessors first and Up Next names the pending
  predecessor. Backup/export schema v12 (imports v1–v12).
- **Focus timer (Phase 3a)** — every Runner step has a collapsible timer:
  countdown, stopwatch, or Pomodoro (25/5 with completed count), with a
  spring ring that flattens under reduced motion. Session-only; logging the
  habit stays the check-in.
- **Health auto check-in (Phase 3b, schema v13)** — opt-in per habit in the
  editor: pick Steps or Active calories, and the habit checks in with the
  day's total once it reaches the numeric goal (Android Health Connect /
  Apple Health, read on-device only, ranged at start/resume). Backup/export
  schema v13 (imports v1–v13). Device verification pending.
- **Score + heatmap widgets (Phase 3c, Android)** — the widget snapshot now
  carries the trailing five weeks and the strongest habit score; two new
  home-screen widgets render today's completion percentage (with the top
  habit score and streak) and a 5×7 completion heatmap. The iOS WidgetKit
  views for the same data are deferred until they can be built in Xcode.

### Release
- Version 0.17.0+24 (versionCode 24).


## v0.16.0 — 2026-12-07

NowPill is now a habit tracker only: the Tasks feature is removed end to end
(UI, navigation, reminders, stats, search, sync, and storage).

### Features
- **Streak milestones** — crossing 7, 30 or 100 days now fires a one-shot
  banner with confetti and a medium haptic. The milestone is remembered per
  habit, so it never repeats; undoing the check-in clears the banner.

### Changed
- **Database schema v9** — the task tables (`tasks`, `subtasks`, `task_lists`,
  `tags`, `task_tags`) are dropped by migration; habit data is untouched.
- **Backup schema v9** — exports no longer contain task lists. Older backups
  (v1–v8) still import; their task entries are ignored.
- **Today** is habits-only (due habits, quit habits, done-today) and no longer
  carries a create-task FAB; creation lives on the Habits tab.
- **Stats/Search/Planner** drop their task series, tag donut, and task
  results; the navigation bar and rail now have four destinations.
- **Bubbly motion** — presses squish and spring back with a bounded
  overshoot (deeper on the Habits FAB), every habit check-off pops a small
  bubble burst, the compact nav bar icons wiggle like the rail's, and habit
  rows spring into the list. The Today hero and all-done banner move to the
  32dp extra-large-increased corner. All of it flattens under reduced motion.
- **Locales** — Portuguese and Arabic are selectable alongside English and
  Spanish. Both ship as scaffolds with a translated core set of navigation and
  action labels; the remaining English fallbacks are tracked in
  `test/fixtures/pending_translations.json` and may only shrink. The core
  navigation, Today, Habits and Stats labels are translated; the remaining
  backlog is in `doc/translations/pending.csv`. Arabic also exercises the RTL
  layout of the navigation shell and two-pane views.
- **Vacation dates** — the editor uses M3's date-range picker for start and
  end together instead of two separate pickers.
- **Navigation rail** — an expanded rail is used from the large breakpoint
  (1200dp) up; 840–1199dp keep a collapsed rail but retain the secondary
  destinations, matching M3's guidance.
- **Habit master–detail** — on expanded and wider windows the Habits tab shows
  the list beside a detail pane with the heatmap and insights; selection is
  mirrored to `?habit=<id>`, so a deep link can open it directly. Compact
  windows keep the full-screen detail route.
- **Resizable panes** — the two-pane Settings, Stats and Habits layouts carry
  a draggable divider in M3's 24dp pane spacer. The width is session-only and
  clamped to a readable minimum.
- **Keyboard** — `Ctrl/Cmd+1…4` switch between the four primary tabs, `g`
  followed by `d/h/s/c` jumps to a tab, and `Ctrl/Cmd+/` opens a localized
  shortcuts help dialog. Habit cards now show an M3 focus ring and respond to
  Enter/Space. The shortcut host holds the router explicitly (it sits above
  the router's context scope), which also fixes the existing search/Today
  shortcuts.
- **Shareable filters** — habit routine, Stats range and planner week now
  live in the URL query string. Reloads, Back/Forward and deep links restore
  the same view; changing a filter uses `replace` so it does not add a
  history entry.
- **Navigation** — habit detail pages are now children of their tab branch,
  so opening one keeps the navigation shell on wide windows and Back returns
  to the list. `/habits/archived` remains a separate top-level route.
- **Settings two-pane** — medium windows now use M3's 50/50 panes instead of a
  custom 220dp category pane; the narrower pane is kept at expanded widths.
- **Week start** — the existing preference now drives the week planner. It is
  tri-state: Monday (ISO), Sunday, or follow the active locale by default.
  Streaks and stats keep their documented ISO weeks; only calendar views move.
- **Dates and times** — the Today subtitle, chat day headings and planner dates
  now use intl locale skeletons instead of hardcoded patterns. The default
  reminder time follows the locale's 12/24-hour convention.
- **Adaptive screens** — Habits, Chat, Stats and Today derive their
  breakpoint from the parent's constraints (via the new `AppWindowBuilder`)
  rather than the app window, so they stay correct inside a pane.

### Fixed
- **Contrast** — the light theme's `onSecondary` and `onTertiary` roles were
  white on the bright coral/amber fills (2.8:1 and 1.8:1). They are now dark
  tints, keeping the brand fills while meeting M3's 3:1 role-pair minimum.
  A regression test checks every core role pair in both light and dark.
- The web PWA no longer locks portrait orientation, which broke tablet and
  resizable-window layouts.

### Under the hood
- New `core/l10n/locale_week_start.dart` and `core/layout/window_size_builder.dart`
  helpers; regression tests for locale formatting, week resolution, adaptive
  constraints and the web manifest.
- `l10n.yaml` now writes an untranslated-messages file; CI fails when a shipped
  locale misses a key or a new ARB message lacks a translator description. An
  RTL two-pane layout test guards the mirrored navigation shell.
- `tool/translation_report.py` generates `doc/translations/pending.csv` — a
  translator-ready backlog with source text, context and placeholders.
- `screen_guard` is vendored under `third_party/` with its Gradle migrated to
  Built-in Kotlin (upstream 0.0.5 applies the Kotlin Gradle Plugin itself,
  which future Flutter versions reject); behavior is unchanged.

## v0.15.0 — 2026-11-29

App lock and screenshot privacy. No data, schema, or export changes — format
stays v8.

### Features
- **App lock** — Settings → Privacy adds an opt-in lock that uses the device's
  own unlock method (biometrics, PIN, pattern or passcode — never an in-app
  secret). It engages on launch and whenever the app returns from the
  background; "Lock now" locks it on demand. A failed or cancelled attempt
  keeps the app locked with a retry action. Devices without a configured lock
  cannot enable it, and a preference restored from a device that had one is
  cleared on launch rather than stranding the user.
- **Screenshot privacy** — a separate opt-in switch blocks screen capture and
  recording: Android via `FLAG_SECURE`, iOS via a secure-layer blur during
  capture. Desktop and web get a Flutter-side cover for app switcher previews.
  Both switches are independent and off by default.

### Changed
- Settings gains a Privacy section with a `/settings/privacy` deep link.

### Under the hood
- New `core/platform` device-lock and screen-privacy abstractions (injectable
  for tests) and a root `LockGate` that replaces the routed app while locked.
- Android now uses `FlutterFragmentActivity` with an AppCompat launch theme for
  the system credential prompt; iOS declares `NSFaceIDUsageDescription`.

## v0.14.1 — 2026-11-29

Adaptive layouts, deep links and localisation completeness. No data, schema, or
export changes — format stays v8.

### Features
- **Adaptive content** — a shared M3 breakpoint/margin helper drives the shell
  and content panes. Wide windows get centred, width-capped content instead of
  phone-width lists stretched across the desktop; Settings gets a
  list–detail pane at medium and wider widths; Tasks becomes a multi-column
  feed on medium+ windows. Charts, the chat composer and the heatmaps now
  respect their available width, and a short-landscape window keeps the
  navigation bar instead of a cramped rail.
- **Bulk selection** — long-press a task or habit card to select several;
  bulk-complete tasks, bulk-check-in habits, or bulk-delete with a single
  Undo action.
- **Undo deletes** — deleting a task, habit or note now offers an Undo action
  that restores the row, everything that cascaded with it (subtasks, tag
  links, check-ins, freezes, relapses, vacation scopes) and clears the local
  sync tombstones.
- **Week planner** — a read-only week view of due tasks and scheduled habits,
  reachable from Today's app bar and the expanded rail. Compact windows get a
  vertical list; wider ones a horizontal week strip. No new storage: everything
  is derived from existing dates and check-ins.
- **Deep links** — named go_router routes for habit detail (`/habits/:id`),
  task editing (`/tasks/:id`) and settings sections (`/settings/:section`), plus
  a branded 404 page and deep-linkable search queries. `nowpill://` links are
  registered on Android and iOS; notification and widget taps now open the
  entity they refer to instead of always landing on Today. Web uses clean path
  URLs (no `/#/`). The onboarding redirect preserves the intended destination.
- **Localisation** — count messages use ICU `plural` forms in English and
  Spanish, notification/channel/file-picker labels follow the active locale,
  percentages use `NumberFormat`, month names in the heatmap and quick-add
  preview come from the ARBs, and directional padding/alignment is RTL-safe.

### Changed
- Update checks are now **on launch or off**; the daily/weekly timers and the
  separate manual mode were removed (the "Check now" button remains).
  Previously saved `daily`/`weekly` preferences migrate to on-launch, and
  `manual` migrates to off.

### Fixed
- Desktop navigation rail items are top-aligned and use one icon/height/treat
  width; count badges now appear only on the compact bottom bar.
- The Settings category pane is narrower (220dp medium, 260dp expanded) so
  the detail pane gets the space.
- The week planner has a back button with a Today fallback for cold deep links.
- Back buttons on Search and Archived habits now fall back to a tab when the
  screen was opened from a cold deep link.
- Chip strips scale with system text; the weekly review's three figures stack
  at large text or in a narrow pane.

### Under the hood
- New `core/layout`, `core/format`, `core/l10n` and `core/deep_links` helpers;
  router/deep-link, ARB-parity and breakpoint regression tests. No new hero
  moments: the all-done celebration remains the product's single hero.

## v0.13.0 — 2026-11-27

Riverpod codegen revisit. (Superseded by the habit-only schema v9 above.)

### Fixed
- Measurable check-ins now advance `updatedAt` even when two amounts are logged
  in the same millisecond, so last-writer-wins sync keeps the newer amount.

### Under the hood
- Re-evaluated the Drift part-file provider blocker at `riverpod_generator`
  4.0.10 (latest resolvable), `riverpod_analyzer_utils` 1.0.0 and
  `analyzer_buffer` 0.3.4. A minimal annotated provider returning
  `Stream<List<Task>>` still fails with "Invalid provider type", and a typedef
  alias does not help — the hand-written providers stay. Result recorded in
  `doc/m3e_spike_decision.md`.

## v0.12.0 — 2026-11-27

Visual fixes for the brand palette and Settings legibility, plus documentation
corrections. (Superseded by the habit-only schema v9 above.)

### Fixed
- **Dark mode brand colors** — without dynamic color, dark now keeps the mint
  primary with coral secondary and amber tertiary. Previously the M3E dark
  template was re-seeded from a single color, dropping both accents.
- **Settings button labels** — connected choice groups (theme, language, motion,
  update check mode) collapse overflowing options into a trailing menu instead
  of ellipsizing them. Paired actions (Export/Import, folder/Sync now) size to
  their labels and wrap on narrow screens or at large system text.
- **About version** — the Settings About card now shows the real package version
  instead of a hardcoded `0.9.2` (v0.10.1 claimed this but still shipped the
  hardcoded value).
- **README** — the backup description now states schema v8 and imports v1–v8,
  matching the code, instead of the stale v7 / v1–v6.

### Under the hood
- The app shell resolves the active M3E template directly instead of relying on
  `deriveDarkTemplate()`; dynamic color still comes from `M3EDynamicColorHost`.
- Added dark-palette and label-truncation regression tests (English/Spanish,
  narrow phone, 2x text).

## v0.10.1 — 2026-11-26

GitHub release updater. (Superseded by the habit-only schema v9 above.)

### Features
- **GitHub release updater** — Settings → Updates offers checks on launch,
  manually, daily or weekly (configurable, off-able). Android downloads the
  ABI-matched or universal APK with the system DownloadManager, verifies its
  SHA-256 and offers install; Linux downloads and verifies the tarball into
  Downloads and reveals the folder. Web/iOS open the releases page.
- The About screen now shows the real package version instead of a hardcoded one.

### Fixed
- **Android install** — the two `http`/`https` browser-query schemes now live in
  separate `<intent>` blocks. The previous single block made all three APKs
  fail with `INSTALL_PARSE_FAILED_MANIFEST_MALFORMED` on fresh installs.

### Under the hood
- Pure release parsing/version comparison in `domain/update_checker.dart`;
  injectable GitHub service, coordinator, and platform installer abstraction.
- Android: INTERNET + REQUEST_INSTALL_PACKAGES permissions, FileProvider path,
  and a verified install MethodChannel. Privacy policy updated to disclose the
  optional GitHub requests.

## v0.10.0 — 2026-11-26

A private **Personal chat** thought stream: short notes you send to yourself.
Local-only and offline, with the same folder-sync and backup treatment as other
data. **Schema, export, and sync format move v7 → v8**; older builds cannot
import a v8 backup (they still import into this build).

### Features
- **"To me" destination** — a fifth tab with a docked composer, day-grouped
  notes (Today / Yesterday / date), trimmed bodies up to 4,000 characters, and
  a two-action delete confirmation. No AI, account, or background network.
- **Links** — `http`/`https` URLs in notes render as underlined `primary` links
  and open in the system browser. Only http/https are recognized; bare `www.`,
  custom schemes and mailto stay plain text. A failed launch shows a snackbar.
- **Splash screens** — a filled brand-mint circle now sits behind the pill logo
  on the Flutter, Android and iOS splash screens, so the logo's white half no
  longer disappears into a white background.
- **Search** — personal notes are a new result group in the existing Search
  screen, using the same accent-insensitive matching as tasks.
- **Backup & sync** — notes travel in exports, daily backups, restore, and
  folder sync (LWW by uuid with tombstones). Pre-v8 payloads import as an empty
  stream.

### Under the hood
- New `ChatNotes` Drift table, DAO, repository and guarded v7→v8 migration.
- M3 Expressive surface: 12dp filled cards, 56dp filled composer, a filled
  40dp send icon button with a 48dp target, `M3EDialog` confirmation, and
  existing `SpringEntrance` geometry/effects tokens with no stagger or new hero
  moments. Five nav destinations stay within M3's 3–5 bar range.
- 24 new tests; full suite passes (568 tests).

## v0.9.6 — 2026-11-25

Material 3 Expressive follow-up: shell-wide ambient motion, spring-animated
progress, and Today dashboard refinements. No data, schema, or export changes — format stays v7.

### Features
- **Ambient backdrop everywhere** — the drifting, morphing decorative shapes
  now live behind all four tabs (one shared instance in the shell), not just
  Today. They freeze under reduced motion and pause off-tab.
- **Animated progress fills** — the measurable-habit bar, habit insights, and
  stats completion rows now spring their fill to each new value instead of
  jumping. Under reduced motion they render a flat, static indicator with no
  wave ticker running.

### Fixed
- **Large text** — the Today hero keeps the ring on the trailing edge at every
  width, and the ring label scales down to fit at 2× text on a narrow phone.
- **Today polish** — greeting and ring share a filled card over transparent
  app bars; the FAB creates a task due today; the progress ring's stroke and
  wave count were tuned; the check pill spins once on check-in and its
  unchecked outline is bolder.

## v0.9.5 — 2026-11-25

Material 3 Expressive conformance pass. No data, schema, or export changes — format stays v7.

### Fixed
- **Foreground roles** — per-entity accent colors are now fills only; text and
  icons on tinted surfaces use `on surface` / `on surface variant`. Where the
  accent is the fill (heatmap cells), `AppSurfaces.onAccent` pairs it with a
  luminance-selected role, verified at 4.5:1 in both themes.
- **Touch targets** — measurable-habit steppers now provide 48×48dp targets.
- **Shapes** — banners snap to M3's 28dp step; nested ripple corners use the
  optical-roundness helper instead of reusing the parent's 12dp radius.
- **Components** — ten deprecated segmented buttons replaced with connected
  button groups; the navigation rail stays collapsed at 600–839dp and expands
  at ≥840dp.
- **Typography** — removed the 9sp heatmap size override and the one non-M3E
  dialog text style.

### Under the hood
- New shared `ConnectedChoiceGroup` wrapper in `core/widgets` and the
  `AppSurfaces.onAccent` helper in `core/theme`.
- Added contrast regression tests and a 48dp stepper target widget test.
- Full audit record, including deliberately retained design decisions, in
  `doc/motion_audit.md`.

## v0.9.4 — 2026-11-24

Expressive design & motion pass. No data, schema, or export changes — format stays v7.

### Features
- **Today hero** — a large flexible app bar carries the date as its subtitle and
  compresses on scroll; the header keeps the greeting, progress copy, and ring.
  At large system text the bar falls back to a small variant and the date moves
  into the header so nothing overflows.
- **Expressive containment** — section headers gain a rectangular accent and
  emphasized count chips; overdue tasks, habits, and quit habits get subtle
  accent washes and borders; completed tasks use the lower-emphasis outlined
  card. Settings groups use elevated cards.
- **Task & habit lists** — spring fade-through on filter changes, routine
  accent/count headers on Habits, and an extended FAB with a label on expanded
  windows (medium FAB on compact/medium ones).
- **Stats** — the three summary tiles become a tonal band using paired
  primary/tertiary/secondary container roles with emphasized numbers; range
  changes replay a spring fade-through.
- **Navigation** — the shell fades/rises the incoming tab without losing branch
  state; the expanded rail gets a brand mark and both navigation components
  show small badges for outstanding tasks/habits.
- **Loading states** — the splash, habit detail, insights, and completion rows
  now use M3E loading/progress indicators.
- **Quick add** — metadata preview chips spring their height open and closed.

### Under the hood
- New shared `SpringEntrance` and `SpringSwitcher` primitives in `core/motion`,
  plus `AppShape` / `AppSurfaces` helpers in `core/theme`. All new motion reads
  the central `MotionTokens` and keeps semantics visible during entrances.
- App bars keep M3's square container and default heights; cards keep M3's
  12dp radius and surface container mappings. Design decisions (bounded
  stagger, rise distances, accent washes) are documented in `doc/motion_audit.md`.

## v0.9.2 — 2026-11-24

Motion craft release. No data, schema, or export changes — format stays v7.

### Features
- **Check-pill polish** — press squish, a two-spring shape/color morph, and a
  crossfading icon: shape bounces on the spatial spring while fill and border
  stay on a non-overshooting effects spring.
- **Completion shapes** — habit badges morph cookie → cookie-nine when a day
  is checked in (both on Today and in the Habits list); the editor's icon
  picker morphs circle → cookie on selection.
- **Celebration** — the progress ring's overshoot is now a scale pop instead
  of an arc beyond 360°, and its bloom runs a two-stage shape morph
  (soft burst → flower → burst).
- **Empty states & onboarding** — Tasks and Habits empty states now use the
  bobbing floating-pill illustration; onboarding step dots and hero shape
  spring between steps.

### Under the hood
- New shared `shape_morph.dart` (cached `Morph` pairs, `MorphShapePainter`,
  `MorphingShape`) and `spring_press.dart` primitives in `core/motion`.
- `FloatingPills` uses a single ping-pong `SequenceMotionController` instead
  of a chained `whenComplete` loop.
- Heatmap cells now spring their fill, border, and pop on backfill instead of
  a fixed 200ms `AnimatedContainer`.
- `MotionScope` retargets descendants on any token change, not only the
  reduced-motion flag. Springs remain centralized in `AppMotion`.

## v0.9.0 — 2026-11-24

History & insights. No schema or export changes — data format stays v7.

### Features
- **Habit insights** — each habit's detail page now shows completion rate over
  a 30- or 90-day window, a progress bar, and the weekday with the strongest
  completion record. Weekly-target habits use met-weeks (pro-rated when a
  vacation shortens a week) and report their most active weekday; quit habits
  show clean-day rate and relapse count instead.
- **Stats insights** — a shared 30/90-day range controls the trend, a new
  habit-completion ranking (tap through to the habit), and a weighted
  routine-comparison card.
- **Archived habits** — the Habits tab opens an Archived habits screen where
  archived habits can be restored or permanently deleted. Archiving still
  keeps history; deleting still cascades.

### Under the hood
- New pure `insights_engine` computes completion windows from day sets.
  Vacation-paused and explicitly frozen days are neutral (excluded from the
  denominator); partial measurable check-ins never count as completions.
- New `habitInsightProvider`, `archivedHabitsProvider`, and session-only
  `statsRangeProvider`; no repository or database changes.

## v0.8.0 — 2026-11-24

Installable builds. No app features or schema changes; data format stays v7.

- Release assets: a signed universal Android APK, arm64-v8a and armeabi-v7a
  APKs, and an x86-64 Linux tarball, each with SHA-256 checksums.
- Added `tool/build_release.sh` for local signed APK builds and a tag-triggered
  `.github/workflows/release.yml` that builds Linux on Ubuntu and publishes the
  assets to the GitHub release.
- README now has a Download section with install instructions and the APK
  signing certificate fingerprint.

## v0.7.0 — 2026-11-24

Routines and scoped vacation. The streak engine is unchanged: only *which*
habits a period pauses is resolved differently. Still local-first.

### Features
- **Routines** — named habit groups (Morning, Evening, …) with colors and
  ordering. The Habits tab gains routine filter chips and section headers;
  an ungrouped "Unrouted" bucket keeps every habit visible. Deleting a routine
  only ungroups its habits.
- **Scoped vacation** — a vacation can pause all habits (the v6 default) or
  just selected routines/habits. Paused days stay neutral, never notify, and
  appear under a collapsed "Paused for vacation" disclosure on Today. A
  routine-scoped vacation follows habits added to that routine later.
- **Stats** — fully paused weeks are skipped in the weekly review comparison;
  paused habits are never "at risk".

### Under the hood
- Schema v7: `Routines`, `VacationScopes`, habit routine links, and an explicit
  `VacationPeriods.allHabits` flag so deleting the last scoped routine can
  never widen a vacation. Guarded v6→v7 migration; v6 backups import as
  all-habits vacations.
- Export envelope v7 carries routines and scopes; folder sync merges them with
  routine-name dedupe, polymorphic target orphan cleanup, natural-key scope
  dedupe, and tombstones.
- Pure `resolvePausedDates` resolves one habit's paused days per habit; the
  streak engine, reminders, widget snapshot, and stats all consume it.
- 490 unit/widget tests plus Linux e2e.

## v0.6.1 — 2026-11-24

Vacation correctness patch. No schema or backup-format change (both stay v6).

- A weekly-target habit now loses a week only when **every active day** of that
  week was paused. Previously a Monday-only vacation excused the whole week.
- Habit reminders skip planned vacation days; adding or removing a vacation
  re-plans them immediately.
- Habits on vacation are no longer listed as "at risk" in the weekly review.

## v0.6.0 — 2026-11-24

Habit depth: quitting and planned time off. Still local-first — no account, no server, no tracking.

### Features
- **Quit habits** — a second habit kind whose streak is the number of clean days
  since the quit date. No daily check-ins: every day is clean until you log a
  relapse (one per day, with an optional note). Relapses reset the current
  streak but keep the best; freeze tokens don't apply. The habit editor lets you
  backdate the quit date, and the kind locks once the habit has history.
- **Upcoming: routines** — v0.7 will group habits into routines and let a
  vacation pause selected routines/habits. v0.6's engine already resolves
  pauses per habit so that extension needs no streak-engine change.
- **Planned vacation** — add inclusive date ranges in Settings. Paused days are
  neutral: not due, not missed, no token spent, no streak gain; a real check-in
  on a paused day still counts. Today shows a vacation banner and drops paused
  habits, and the heatmap marks those days as paused.
- **Replay intro** — Settings → About replays the first-run walkthrough without
  re-seeding starter habits.

### Under the hood
- Schema v6: `HabitRelapses`, `VacationPeriods`, and `Habits.kind`, with a
  guarded v5→v6 migration. Export envelope v6 imports v1–v5 payloads (old habits
  become build habits). Folder sync carries relapses and vacations with LWW,
  natural-key relapse dedupe, parent-orphan cleanup, and tombstones.
- Pure domain: `replayStreak` gains an opt-in quit branch and a `pausedDates`
  set; `expandPausedDates` resolves ranges to local day keys; heatmaps gain
  `relapsed` and `paused` states with screen-reader labels.
- 460 unit/widget tests plus Linux e2e; new coverage for the v6 migration,
  quit replay, vacation replay/range expansion, merge rules, and the relapse /
  vacation UI.

## v0.5.0 — 2026-11-24

First run, project organization, and a quieter accessibility pass. Still
local-first — no account, no server, no tracking.

### Features
- **First-run onboarding** — a three-step intro (what the app is, optional
  starter habits, ready to go) shown once per device. Pick from Drink water,
  Move for 10 minutes, and Read a few pages; skip seeds nothing. The flag is
  local, so restoring a backup on a fresh device still shows the intro.
- **Task lists** — group tasks into named, colored lists and filter by them
  from the Tasks tab. Create and rename inline; deleting a list moves its tasks
  to Inbox instead of deleting them. Recurring tasks stay in their list.
- **Weekly review** — a new Stats card recapping the last complete week
  (check-ins, tasks, delta vs. the week before), best streak, habits whose
  streak is at risk today, and open tasks due in the next seven days.

### Under the hood
- Schema v5 (`TaskLists` + `Tasks.listId/listUuid`) with a guarded v4→v5
  migration; export envelope v5 imports v1–v4 backups (old tasks land in the
  inbox). Folder sync carries lists with LWW merge, name dedupe, and soft
  references — a missing list never drops its tasks.
- Accessibility: screen-reader labels for month/year heatmap days, the progress
  ring, streak odometer, token wallet, and all three stats charts; decorative
  confetti excluded from semantics; large-text sizing for the progress ring,
  filter strips, and bottom navigation.
- 429 unit/widget tests plus Linux e2e; new coverage for the v5 migration,
  list soft-delete/export/merge, onboarding seeding, the weekly-review engine,
  and tap-target/2× text-scale guidelines.

## v0.4.0 — 2026-11-23

Daily-driver delight: ask in plain language, find anything, see the whole year,
check off from the launcher, and sync through a folder on the web too.
Still local-first — no account, no server, no tracking.

### Features
- **Natural-language quick-add** — type “tomorrow at 5pm pay bills #finance
  !high” and watch live preview chips for date, time, recurrence, tags, and
  priority before submitting. Pure EN/ES parser, no AI or network; plain input
  keeps the pre-v0.4 behavior (due today 23:59).
- **Global search** — one reactive screen across task titles/notes/subtasks,
  habit names/notes, and tags. Case- and accent-insensitive; tap a result to
  jump straight to it. Available from every tab.
- **Year heatmap** — a 53×7 GitHub-style grid alongside the month grid on habit
  detail, with the same shared day-state rules, month labels, and ≤30-day tap
  backfill. One fade-in instead of hundreds of individual springs.
- **Interactive home-screen widgets** — the summary widget now offers a Check
  pill for the next undone habit, and a new “Today's habits” list widget shows
  every due habit with a per-habit check pill. Taps write through the same
  repository (sync-safe): a live engine while the app is open, a short-lived
  headless engine when it is closed. iOS AppIntents sources ship (build needs
  macOS).
- **Web folder sync** — Chromium browsers can pick a folder via the File System
  Access API; the handle is kept in IndexedDB so sync resumes after a reload,
  with permission re-request on manual sync. Same per-device envelope files and
  merge as Android/desktop — two tabs with different device ids converge.

### Quality
- 415 unit/widget tests plus Linux e2e; emulator-verified widget check-ins on
  both code paths and browser-verified two-tab folder sync (Chromium 158).

## v0.3.0 — 2026-11-23

Sync & daily-driver core: your data follows you across devices, backs itself
up, and reminders act without opening the app.

### Features
- **Folder sync (optional, off by default)** — keep devices in step through a
  folder you choose (Syncthing, Dropbox, iCloud Drive, a shared drive…). No
  account, no server: each device writes its own envelope file and a pure
  last-writer-wins merge (with tombstones for deletes/undos) converges them.
  Android uses the system folder picker with a persisted permission; desktop
  uses the native directory picker. Reactive cycles on every change, plus
  poll / app-resume / manual "Sync now". Live status in Settings. Web folder
  sync is planned for v0.4.
- **Automatic backups** — a daily snapshot on first launch of the day, last 7
  kept, listed in Settings with an explicit confirm-to-restore. Nothing is ever
  restored automatically.
- **Measurable habits** — optional numeric daily goal (e.g. 8 glasses). A Today
  stepper logs partial progress (shown, but only 100% counts toward the
  streak); the heatmap shades partial days; backfill completes the whole goal.
  Existing habits are unchanged.
- **Notification actions** — Done / Snooze (10 min / 1 hour) right on the
  reminder. Android handles them in a background isolate even when the app is
  closed (writes go through the same database, so sync picks them up); iOS
  category sources ship (build needs macOS).

### Under the hood
- Schema v3 (cross-device identity: per-row uuid + updatedAt, tombstones) and
  v4 (measurable amounts), both with guarded migrations; export envelope v4
  still imports v1–v3 backups.
- 314 unit/widget tests + Linux e2e; emulator-verified two-device merge,
  reactive tombstone propagation, and background Done action.
- CI actions bumped to current majors (checkout v7, setup-java v6, cache v6,
  upload-artifact v7) — clears the Node-20 deprecation annotations.

### Store prep
- Signed release AAB, phone screenshots (1080×2400), privacy policy + Play
  data-safety copy in `store/`.

## v0.2.0 — 2026-11-23

Six feature drops on top of v0.1.0, plus store-release preparation.

### Features
- **Manual freeze mode** — per-habit Auto/Manual toggle in the habit editor.
  In manual mode you decide when to spend a token: tapping a missed heatmap day
  opens a Backfill / Freeze ❄ choice (when a token is available), and tapping a
  frozen day removes the freeze (refund). Existing habits stay in auto mode.
  Schema v2 (`Habits.freezeMode` + `HabitFreezes`) with a v1→v2 migration;
  export envelope v2 carries freezes and still imports v1 backups.
- **Web reminders** — in-tab reminder timers with a browser permission flow and
  a test-fire button in Settings (the web plugin only fires immediate
  notifications via its own service worker, so scheduled occurrences use
  in-page timers while the tab is open).
- **Translations** — full English + Spanish catalogs (~180 keys) covering every
  screen, dialog, and semantics label; a Language picker in Settings
  (System / English / Español) with live switching.
- **Home-screen widgets** — a today-summary widget showing done/total progress,
  a progress bar, and your top habit streak; tap opens the app. Android uses a
  RemoteViews AppWidget fed by a reactive snapshot controller (every check-in,
  completion, CRUD, and import refreshes it); iOS ships WidgetKit Swift sources
  + App Group integration steps (compiling requires macOS).
- **Store-release prep** — application ID `app.nowpill` across Android, iOS, and
  Linux; a two-tone pill launcher icon (legacy + adaptive Android, full iOS
  icon set); release signing via a local upload keystore with a debug-signing
  fallback so CI keeps building; store listing copy in `store/listing.md`.

### Quality
- New e2e journey: backup export → mutate → import through the real Settings UI
  with real file bytes (the platform dialog is the only substituted layer),
  plus an invalid-backup rejection path.
- Motion re-audit: the new surfaces (freeze choice dialog, language picker,
  widgets) add no ad-hoc animation — see `doc/motion_audit.md`.
- Dark-mode + light-mode visual pass with screenshots in `doc/screenshots/`.
- 235 unit/widget tests + 5 Linux e2e journeys, analyze/format clean.

## v0.1.0 — 2026-11-23

First feature-complete release. Local-first habit tracker + to-do list with a
Material 3 Expressive design system and spring-driven motion.

### Features
- **Today dashboard** — greeting/date header, spring progress ring, overdue →
  habits → tasks-due → done sections, quick-add bar, all-done celebration
  (ring overshoot, shape burst, confetti), floating-pill empty states.
- **Tasks** — subtasks, tags, priorities, due dates, recurring tasks
  (complete → spawn next occurrence anchored to the cadence), swipe-to-complete,
  Today/Upcoming/All/Done filters, full editor sheet.
- **Habits** — daily / weekdays / weekly-target schedules, curated icons and
  brand colors, notes, monthly heatmap with ≤30-day tap-backfill, streak
  odometer, freeze tokens (auto-earned every 7 streak days / 4 weeks, cap 3,
  auto-consumed to bridge a missed day, refunded on backfill), archive & delete.
- **Stats** — 30-day trend chart, weekly summary bars with delta, streak
  leaderboard (day/week units), tag donut, staggered entrance.
- **Reminders** — next-N weekday-aware occurrences per habit + one-shot task
  reminders; exact alarms on Android with graceful inexact fallback and a
  settings-intent Allow flow; iOS priming screen; Linux in-app fallback;
  web no-op with UI hint; boot receiver restores schedules after reboot;
  reschedule on CRUD/check-in/import/app-resume.
- **Settings** — theme mode, motion scheme (expressive/standard, honors OS
  reduce-motion), Material You dynamic color, default reminder time, week start,
  notification status + test notification.
- **Backup** — versioned JSON export (save dialog / share / web download) and
  replace-all import behind a confirm dialog.

### Quality
- Pure, unit-tested domain engines: streak replay, recurrence, schedules,
  reminder planner, stats.
- 194 unit/widget tests; 5 integration tests on Linux + Android emulator
  (check-in → streak, recurring spawn, backfill → freeze refund, plus frame
  budgets for the celebration and heatmap).
- GitHub Actions CI: analyze → format → build_runner → tests → web + APK
  builds + headless Linux e2e.
- Motion audit: every animation reads central spring tokens, retargets safely
  on scheme change, and honors reduce-motion (`doc/motion_audit.md`).

### Known limitations
- iOS builds require macOS + signing (platform files included).
- App ID `com.example.nowpill` is a placeholder — change before store release.
- Cloud sync deferred to a later release; data is local with JSON backup.
