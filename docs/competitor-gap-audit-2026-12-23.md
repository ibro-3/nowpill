# Competitor gap audit — NowPill v0.70.0

Date: 2026-12-23 · Scope: feature-level comparison against habit trackers on
GitHub, Google Play, the App Store and vendor sites. No competitor assets,
names or copy are reused; this is a gap list only.

## Sources checked

| App | Where | What it is |
| --- | --- | --- |
| Loop Habit Tracker | GitHub `iSoron/uhabits`, Play, F-Droid | OSS Android tracker, 5M+ installs, habit score, widgets, CSV/SQLite export, Tasker |
| Habitica | GitHub `HabitRPG/habitica`, habitica.com, Play, App Store | RPG gamification, parties, challenges, web + mobile + Wear OS |
| HabitKit | App Store/Play via 2026 comparison roundups | Grid tracker, count/measure/quit habits, stay-below limits, free days |
| Streaks | App Store via roundups | Apple-only, 24 tasks, 80+ Health auto-complete types, Watch, shared tasks |
| Habitify | Roundups, vendor site | Cross-platform sync, API/MCP, Siri, Zapier/IFTTT, calendar, location reminders, health + Fitbit/Strava/Screen Time |
| TickTick | Roundups | Tasks + habits, every platform |
| Daylio | Roundups | Mood journal with goals, Year in Pixels |
| Finch | Roundups, vendor | Pet/self-care companion, mood, breathing, quizzes, seasonal events |
| HabitNow | Play, reviews | Android habits + to-dos + calendar + timers, app lock, one-time premium, 5M+ |
| Routinery | routinery.app, App Store | Routine timer with per-step timing, voice, sharing, watch, MCP |
| OSS GitHub peers | Table Habit (`FriesI23/mhabit`), Habo (`xpavle00/Habo`), Streak (`InlitX/streak`), LET (`p32929/let`), Habitat (`AryanshTripathi/Habitat`), HabitFlow (`dem0saic/habitflow`) | WebDAV/E2EE sync, to-dos, forecasting, timeline, challenges |

NowPill facts come from `README.md` and spot checks in `lib/` (noted below).

## Where NowPill already leads

- **Privacy and ownership**: no account, local SQLite, app lock, screenshot
  blocker, open source (MIT). Loop has no lock; Habitify and Habitica require an
  account for sync.
- **Streak engine**: replay-derived streaks, freeze tokens, manual freeze,
  explicit skip days (`lib/data/repositories/habit_repository.dart`),
  vacation scopes, backfill refunds, Habit Score.
- **Backup and portability**: versioned zip backups with voice audio, 7-day
  automatic snapshots, CSV both ways, Loop import, folder sync with LWW merge
  and tombstones.
- **Widgets (Android)**: six widget types, native config activity, lock-screen
  readiness, 2x text, RTL, Quick Settings tile, launcher shortcuts.
- **Tracking breadth**: measurable goals with both `atLeast` and `atMost`
  (`lib/domain/enums.dart`), timed goals, routines, quit habits with relapses,
  mood correlation, health auto check-in, voice notes with on-device
  transcription, chat-to-self.
- **Accessibility and localization**: screen-reader labels, 2x text regression
  tests, four shipped languages with RTL.

## Gaps, ranked

### P0 — parity with the core "tracker" promise

| # | Gap | Who has it | NowPill status | Why it matters |
| --- | --- | --- | --- | --- |
| 1 | **Cross-device sync that works on iOS** | Habitify, Habitica, TickTick, Table Habit (WebDAV), Habo (E2EE self-hosted) | Folder sync is Android-only (`isSyncFolderSupported`, `lib/data/sync/sync_folder.dart:112`) | Two devices is table stakes; iOS users currently get export/import only |
| 2 | **Shipped iOS parity** | Streaks, Habitify, HabitKit | WidgetKit sources need Xcode; HealthKit and the ongoing timer notification are `[ENV]` | iOS is a declared platform but several headline features are unbuilt |
| 3 | **Import from major competitors** | Loop imports Tickmate/HabitBull/Rewire; Table Habit imports Loop | Only NowPill JSON/CSV and Loop wide CSV | Importers are cheap and remove the biggest switching cost |
| 4 | **Web/desktop access** | Habitify, TickTick, Habitica, Routinery web planner | Android + iOS only | Needed for planning at a desk and for cross-device sync |

### P1 — retention and depth gaps

| # | Gap | Who has it | NowPill status | Note |
| --- | --- | --- | --- | --- |
| 5 | **Habits + one-off to-dos + calendar** | HabitNow, TickTick, Habitat (24h timeline), Streak (projects/tags/spaced review) | Week planner only | Users otherwise keep a second app for "pay the bill Friday" |
| 6 | **Automation surface** | Habitify (API, MCP, Siri, Zapier/IFTTT), Loop (Tasker), Routinery (MCP), Habitat (widgets/deep links) | Deep links, QS tile, Android shortcuts | Add App Intents/Shortcuts, Tasker, and a read-only API or MCP server |
| 7 | **Location/situation reminders** | Habitify, Routinery Premium | Time-based reminders only | Low effort next to existing exact alarms |
| 8 | **Standalone mood and journaling** | Daylio, Finch, HabitNow daily notes | Mood is captured only on check-in days (the app's own Stats caption says so) | A mood entry should not require a habit check-in; add prompts and photo/voice |
| 9 | **Real challenge journeys** | Habitica challenges, Finch events, HabitFlow 3/7/21-day challenges | Template packs only set an end date (`lib/features/habits/templates.dart`) | Progress track + reward, not just an end date |
| 10 | **Motivation beyond trophies** | Habitica RPG, Finch pet, LifeUp, Habit Rewards | Trophy shelf + milestones | Self-rewards are already a P1 in the old plan; a treat wallet fits the freeze-token economy |
| 11 | **Health metric breadth** | Streaks (80+ Health types), Habitify (Fitbit/Strava/Screen Time) | 5 metrics (steps, calories, sleep, workout minutes, distance) | Add water, mindful minutes, medication, weight, heart rate |
| 12 | **Wearable apps** | Streaks (Watch), Habitica (Wear OS), Habitify, Routinery | None | Check-in from the wrist is the lowest-friction logging |
| 13 | **Guided programs/coaching** | Finch, Fabulous | Templates + weekly review | Multi-week guided courses and breathing exercises |
| 14 | **Routine-runner depth** | Routinery (voice, auto-next, white noise, breathing, context notes, sharing) | Runner with per-step focus timer | NowPill already has the runner; add voice and per-step durations |
| 15 | **Social accountability (opt-in)** | Habitica parties/challenges, Streaks shared tasks, Routinery sharing | Solo only | Keep it opt-in and account-free if possible; otherwise leave as a non-goal |

### P2 — polish and reach

| # | Gap | Who has it | Note |
| --- | --- | --- | --- |
| 16 | Forecast of upcoming days with reasons | LET | NowPill has "at risk tonight"; extend to a 14-day forecast |
| 17 | Hour-of-day consistency insight | Streak | "When are you most consistent?" |
| 18 | Interval timer (work/rest repeats) | HabitNow | Pomodoro exists; an interval mode is a small addition |
| 19 | Photo per habit day | Streak | Voice notes exist in chat, not on habit days |
| 20 | SQLite export | Loop | CSV and zip JSON already exist |
| 21 | More languages / community translation platform | Habitify and others | Four languages ship; Weblate/Crowdin would scale it |
| 22 | F-Droid listing | Loop | Important for the open-source audience |
| 23 | Multiple discrete completions per day | HabitKit | The measurable amount covers most cases, but not "8 taps of water" as events |
| 24 | App blocking / screen-time schedules | Forest (Deep Focus, Time Guard) | Natural extension of the existing focus timer |
| 25 | Group focus rooms / leaderboard | Forest (Plant Together) | Social focus without a full social graph |

## Deliberate non-goals (do not copy)

- Account-required cloud sync and server dependency (Habitify, Habitica).
- Punishment economies: HP loss, level loss, party damage (Habitica; already
  rejected in the 2026-12-08 design).
- Ads/subscriptions as the default (HABIT-TRACKER's AdMob/IAP model,
  Habitica ads).
- Pet-first or RPG-first design that subordinates tracking accuracy
  (Finch, Habitica).
- Streak-shaming; NowPill's freeze/skip/vacation model is the differentiator.

## Deep dives (subagent research)

### Habitica

Gamified task manager (retro RPG). Web, iOS, Android, Wear OS; account and
server sync required. Free tier with no ads; subscription $4.99/mo–$47.99/yr;
Gems sold separately; Group Plans $9/mo + $3/member. Full REST API v3 with
webhooks, 18 languages.

- **Strengths:** the best social gamification anywhere (parties, boss quests,
  challenge marketplace with gem prizes, group task boards), a usable free
  tier, a public API, open-source self-hosting.
- **Weaknesses (2026 reviews):** dated/confusing UI, poor offline behaviour,
  stale widgets, weak subscription value, reliability and privacy complaints.
- **Gaps vs NowPill:** party/quest accountability, challenge marketplace,
  shared task boards with assignment, RPG progression and cosmetics, web and
  Wear OS clients, official API + webhooks, custom reward shop.
- Sources: habitica.com/static/faq · habitica.com/static/group-plans ·
  apidoc.habitica.com · github.com/HabitRPG/habitica

### TickTick

Cross-platform to-do list + calendar + habit tracker + Pomodoro + Eisenhower
Matrix. iOS, Android, Windows, macOS, Linux, web, Apple Watch, Wear OS,
widgets. Account and cloud sync (no E2EE); offline-tolerant. Free tier capped
at 5 habits and 2 reminders; Premium $4.99/mo or $49.99/yr (raised from
$35.99 in 2026). Official MCP server on both tiers.

- **Strengths:** the best all-in-one task/calendar/habit/focus bundle with
  native apps everywhere, deep widgets, and broad automation hooks.
- **Weaknesses (2026 reviews):** unannounced 39% price rise, calendar views
  paywalled, sync delays and rare data loss, widget/reminder bugs, no E2EE.
- **Gaps vs NowPill:** full task manager and calendar, timeline/Kanban,
  shared lists, AI assistant and voice capture, official MCP,
  Zapier/IFTTT/Alexa/Siri, Apple Watch and desktop clients, calendar
  subscriptions, location reminders, white-noise focus sessions.
- Sources: ticktick.com/upgrade · help.ticktick.com · zapier.com/apps/ticktick

### Kairos

AI-coached habit tracker + journal + deep-work timer + inbox, web app
(meetkairos.app; the name is shared by several unrelated apps). Browser only,
account-based cloud sync, EU servers. Free Basic (3 habits); Pro ≈$7–9/mo;
Limitless ≈$15–19/mo; lifetime $299–$599. Daily/weekly habits only, no
streak protection by design.

- **Strengths:** identity-based hierarchy (decade → identity → habit), an AI
  coach that adapts after missed days instead of guilt-tripping, journal with
  morning briefings, integrated focus workspace, encrypted journal/inbox.
- **Weaknesses:** pre-launch feel with waitlisted payments, web-only, no
  wearables or health data, subscription-led, unproven, English only, no
  streak protection, weak security headers.
- **Gaps vs NowPill:** AI coaching/briefings, guided journaling, integrated
  inbox/focus workspace. NowPill leads on native mobile, local-first
  operation, schedules, widgets, health, backup and privacy.
- Sources: meetkairos.app · legit.show/s/meetkairos-app

### Grit

Highly customisable Apple-only habit and routine tracker (GrittyApps;
disambiguated from the open-source Android Grit). iPhone, iPad, Mac, Apple
Watch, Vision Pro; iCloud sync. Free with a 3-habit cap; Premium
≈$1.99–9.99/mo, $12.99–29.99/yr or $19.99–44.99 lifetime (regional/promo
variation).

- **Strengths:** deep customisation (HEX colours, units, goals, intervals),
  Watch and interactive widget check-ins, Apple Health auto-completion,
  ADHD-friendly routine grouping, 32+ languages.
- **Weaknesses (recent reviews):** the 3-habit paywall, paywalled stats,
  crashes/freezes, billing and restore complaints, lag with many habits,
  reports of lost history, widget glitches, Apple-only, not a planner,
  inconsistent pricing.
- **Gaps vs NowPill:** Apple Watch app, Siri, iCloud sync, mature Apple
  Health auto-check-in, 32+ languages. NowPill leads on Android, schedules,
  quit habits, freeze/skip/vacation, reminders with actions, backup, app lock
  and open source.
- Sources: apps.apple.com/us/app/grit-daily-habit-tracker/id6446997766 ·
  gritapp.net

### Rize

Nervous-system-first wellness app: mood/PIES check-ins, journaling,
breathwork, meditation and an AI guide ("Lumina"), by Rize Wellness Ltd
(rizeapp.ca; disambiguated from rize.io time tracking and other Rizes).
iPhone + Android beta, account-based, encrypted local database with
Supabase metadata sync. Free during open beta, then $14.99/mo or $99.99/yr.

- **Strengths:** the no-streak, no-guilt model; AI that checks in before
  suggesting; breathwork + meditation + journaling in one place; encrypted
  local storage; cross-platform beta.
- **Weaknesses:** beta from a tiny pre-seed startup, no actual habit
  tracking, journal excerpts sent to AI providers, 18+ only, limited
  integrations.
- **Gaps vs NowPill:** guided breathwork/meditation, conversational AI
  companion, multi-dimensional mood check-ins, community features and planned
  wearable import. NowPill leads on everything tracking-related.
- Sources: rizeapp.ca · auth.rizeapp.ca/privacy-policy

### HabitNow

Android-only habit tracker + to-do list + routine planner + timer
(`com.habitnow`, HabitNow Apps, Argentina). 5M+ installs, 4.8★ from ~94K Play
reviews (Dec 2026). No account needed; optional Google sign-in only for
Premium purchases and cloud backup. Free tier caps habits (~7 reported);
one-time Premium (Play IAPs $0.99–$11.99, regional variation).

- **Strengths:** habits, tasks and timers in one app, deep reminder/alarm
  control, one-time price, month calendar.
- **Weaknesses (recent reviews):** Android-only with no true sync, low free
  cap, widget/notification unreliability, alarms firing after completion,
  late notifications, backup/restore confusion, limited widget variety.
- **Gaps vs NowPill:** to-dos merged with habits on a calendar, interval
  timer (work/break), priorities/categories/lists, alarm-style reminders,
  templates/challenges, Google-account cloud backup. NowPill leads on
  cross-platform, sync merge, widgets, health, backup and privacy.
- Sources: play.google.com/store/apps/details?id=com.habitnow ·
  habitnow.app

### Forest

Gamified Pomodoro focus timer and app blocker (Seekrtech, since 2014).
iOS, Android, Chrome/Firefox extensions; account sync. Free core; Forest Plus
subscription ($5.99/mo or $35.99/yr, Dec 2026); "Contains ads" on Play despite
no-ads framing. Not a habit tracker.

- **Strengths:** best-in-class gamified focus loop, real app blocking,
  cross-platform sync, real tree planting, strong free tier.
- **Weaknesses:** the 2026 redesign drew heavy 1-star backlash (extra taps,
  lost totals and favourites; newest reviews averaged 2.1★), crashes, stuck
  timers, lost history, subscription prompts for former Pro users.
- **Gaps vs NowPill:** app blocking and screen-time schedules, browser/
  desktop focus, group focus rooms and leaderboards, ambient soundscapes and
  guided breathing, real-world impact, seasonal events. NowPill leads on
  habit tracking, local-first data, screens and widgets.
- Sources: forestapp.cc · apps.apple.com/.../id866450515 ·
  play.google.com/store/apps/details?id=cc.forestapp

## Recommended next step

Pick one P0 and one cheap P1:

1. **Sync**: implement a WebDAV or E2EE relay sync for both platforms
   (the LWW merge and tombstones already exist in `lib/domain/sync_merge.dart`).
2. **Importers**: add HabitKit, Habitify, TickTick and Daylio importers beside
   the Loop one.
3. **Automation**: App Intents/Shortcuts + Tasker before a full API.

Any of these turns NowPill from "the most feature-dense local tracker" into
"the one you can move to and use everywhere", which is what the competitors
currently win on.
