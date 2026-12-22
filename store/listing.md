# NowPill — Store Listing

## App name
NowPill

## Short description (≤80 chars)
Build streaks, keep habits. A playful tracker that stays offline.

## Full description
NowPill is a playful, local-first habit tracker wrapped in
Material 3 Expressive design and smooth, spring-driven motion.

BUILD STREAKS THAT STICK
• Daily, weekday, or weekly-target habits with curated icons and colors.
• A rolling streak odometer, a monthly heatmap, and a full-year activity grid
  you can tap to backfill (last 30 days).
• Freeze tokens earn automatically and bridge a missed day — or spend them
  yourself in manual mode. Backfilling a frozen day refunds the token.
• Measurable habits: set a numeric daily goal (8 glasses, 30 minutes…) and log
  it on Today with one amount pill — tap to add, long-press for exact entry.
  Only reaching 100% counts toward the streak.
• Focus timers: a timed goal runs a countdown from Today or the habit page,
  with pause, resume and finish.
• Auto check-in from Health: let a habit check itself in from steps, sleep,
  workouts, active calories or distance (Health Connect or Apple Health,
  on-device only).
• Habit stacking: chain a habit after another one and get a nudge when the
  anchor is done.

SEARCH ANYTHING
• Global search across habits and personal notes — find anything in a tap.

A TODAY SCREEN THAT CELEBRATES
• Habits due today, a spring progress ring, and quit-habit clean-day streaks.
• An Up next card that ranks the habit to do next.
• Finish everything and enjoy a confetti celebration.
• An evening wrap-up after 20:00 (optional) sums up your day, leaves one line
  for tomorrow-you, and previews what is next.
• A one-shot ceremony when a streak reaches 7, 30, 100 or 365 days.

STAY ON TRACK
• Reminders with exact alarms on Android (graceful fallback) and iOS.
• Home-screen widgets: today's progress and your top streak, plus a “Today's
  habits” list with one-tap check pills — no need to open the app. They follow
  your language and its text direction, including right-to-left.
• Done / Snooze actions right on the reminder — check off a habit without
  opening the app.

SEE YOUR PROGRESS
• 30/90-day trend, weekly summary, and streak leaderboard.
• Per-habit completion rates and best weekdays, plus routine comparisons.
• A mood card: after a check-in, say how it felt, then see completion split by
  mood band with a week-by-week mood trend.
• Archived habits stay browsable — restore them or delete them for good.

PRIVATE BY DESIGN
• Everything stays on your device. No account, no cloud, no tracking. The
  Google Play version makes no outbound app requests; (GitHub-only builds can
  optionally check GitHub for updates; you can turn that off in Settings.)
• "To me": a private, offline chat with yourself. Notes run as a stream of
  bubbles; swipe one to reply, or long-press to reply, copy or delete, and a
  reply quotes the note it answers. On Android and iOS you can record voice
  memos that play back with an on-device transcript. Links you type become
  tappable, and everything is included in the same backups and optional folder
  sync as the rest of your data.
• Versioned JSON export/import (zipped, voice memos included) so your data is
  always yours.
• Automatic daily backups (last 7 kept) with one-tap restore.
• Optional folder sync: keep devices in step through a folder you choose
  (Syncthing, Dropbox, iCloud Drive…). No
  server — the files stay yours.
• A local, in-memory diagnostics log for bug reports: nothing is sent anywhere
  unless you export it and share it yourself.

MAKE IT YOURS
• Material You dynamic color, light/dark/system themes.
• Expressive or reduced motion (honors your accessibility setting).
• Warm shape-orbit illustrations on empty states, and a quieter look across
  the app.
• Screen-reader labels and large-text-friendly layouts.
• Quit habits: count days clean from your quit date, log relapses when they happen.
• Routines: group habits and pause only the routines you choose.
• Planned vacations: date ranges that pause habits without breaking your streak.
• English, Spanish, Portuguese and Arabic.

## Category
Productivity

## Tags
habit tracker, streaks, productivity, offline, material design

## Content rating
Everyone

## Privacy
No data collected. All data stored locally on-device. Optional folder sync
reads/writes only the user-chosen folder; the app itself transmits nothing.
The Google Play (`play`) build has no GitHub self-updater; update checks are a
GitHub-build-only feature.
Full policy + Play data-safety answers: `store/privacy-policy.md`.

## Screenshots
Recaptured as of v0.70 with the headless capture tool:
`flutter test tool/screenshots/capture_test.dart` writes light/dark PNGs to
`doc/screenshots/1.0/`, and `python3 tool/compose_screenshots.py` composes the
README splits plus the Play set.

**Play-ready phone screenshots** (1080×2160, 2:1, no alpha) live in
`store/screenshots-play/`: Today, Habits, habit detail, Stats, the mood card,
the focus timer, "To me", and Search. Re-verify in Play Console. The iOS App
Store screenshots still need a Mac, and the launcher-widget capture needs a
device pass. `store/screenshots/` keeps the older 1080×2400 device captures.

## Play assets
- **App icon 512×512 (32-bit PNG with alpha, ≤1 MB):** `store/play-icon-512.png`.
- **Feature graphic 1024×500 (no alpha):** `store/feature-graphic-1024x500.png`
  (generated starting point; refine artwork before upload).
