# Phase 2 roadmap — remaining competitor-gap audit items

> **For agentic workers:** each row below becomes its own implementation plan
> via superpowers:writing-plans (one subsystem per plan). This document is the
> sequencing and dependency record, not a single executable plan.

**Spec:** `docs/competitor-gap-audit-2026-12-23.md`
**Phase 1 (done):** P0-1 cross-platform folder sync (merged `9cd31c5`), P1-8
standalone mood & journaling (merged `e963b0e`).

## Goal

Close the audit's remaining P0 gaps, then the high-leverage P1 gaps, keeping
every plan independently shippable and testable.

## Sequencing

### Phase 2A — finish P0 parity

| Order | Audit item | Why here | Verification host |
| --- | --- | --- | --- |
| 1 | **P0-3 Competitor importers** (HabitKit, Habitify, TickTick, Daylio, CSV/JSON beside the Loop importer) | Cheapest remaining P0; removes the biggest switching cost; pure Dart, fully testable on Linux | Linux |
| 2 | **P0-2 Shipped iOS parity** (WidgetKit target, HealthKit auto check-in, ongoing timer notification) | Declared platform with unbuilt headline features; needs macOS + device pass | macOS + device |
| 3 | **P0-4 Web/desktop access** | Largest item; needs a platform-expansion spike (Flutter web build of the Drift/sqlite3 stack, folder-sync on web Chromium per the existing `syncUnsupported` copy) before an implementation plan | Linux spike first |

### Phase 2B — high-leverage P1

| Order | Audit item | Why here | Verification host |
| --- | --- | --- | --- |
| 4 | **P1-6 Automation surface** (App Intents/Shortcuts, Tasker intent receiver, read-only API or MCP) | Audit's own "recommended next step"; builds on deep links + QS tile that already exist | Linux + device |
| 5 | **P1-9 + P1-10 Challenge journeys & self-rewards** (one plan: progress tracks + a treat wallet on the existing template packs; the old 2026-12-07 plan already sketched the reward wallet) | Retention depth; no new platform deps | Linux |
| 6 | **P1-5 Habits + one-off to-dos + calendar** | Biggest product change; schedule after 2B-4/5 so deep links and challenge plumbing exist to reuse | Linux |

### Phase 2C — remaining P1 (pick as needed)

| Audit item | Note | Verification host |
| --- | --- | --- |
| P1-11 Health metric breadth (water, mindful minutes, medication, weight, heart rate) | Extends the existing `HealthMetric` enum + auto check-in engine | Linux + device |
| P1-7 Location reminders | Low effort next to exact alarms; needs `flutter_native_geolocator`-class dep decision | Linux + device |
| P1-14 Routine-runner depth (voice, per-step durations, context notes) | Extends `lib/features/runner` | Linux + device |
| P1-13 Guided programs / coaching | Content-heavy; design pass first | Linux |
| P1-12 Wearables (Watch / Wear OS) | Two platform targets; separate plans each | macOS / device |
| P1-15 Opt-in social accountability | Backend decision required first; likely a non-goal per the audit's guardrails | decision |

## Carry-over cleanup (fold into the next relevant plan)

From the mood & journaling final review (deferred minors):

- A browse surface for past journal entries (the plan's unbuilt `daily_note_card`).
- Stale "mood is check-in-only" comments and `statsMoodNotEnough` copy in all
  four locales.
- Journal title shows the raw `yyyy-MM-dd` key; "today" prompt on past dates.
- `/journal?date=` query is unvalidated.
- Clear-button visibility / seed-clobber / `.loggedValue` polish in the sheet.

Suggested homes: browse surface + date polish → the P1-5 planner plan; copy +
validation polish → whichever plan next touches l10n or the router.

## Dependencies and constraints

- No plan may add account-required cloud sync, punishment economies, ads, or
  subscription defaults (audit non-goals).
- Schema bumps follow the v17 pattern: guarded migration, `kSyncRowKeys` +
  parity test, export version + matrix fixture, four-locale ARB with
  `@key` descriptions.
- iOS-touching plans (2A-2, 2C wearables) cannot be verified on this Linux
  host; each must record the macOS/device gate in its ledger like the folder
  sync plan did.
- Every plan ends with: analyze, format, full `flutter test`, translation
  report, whole-branch review.

## Plans written

**P0-3 Competitor importers** — `docs/superpowers/plans/2026-12-25-p0-3-competitor-importers.md`
(merged; TickTick deferred to its own plan because its habits export as
XLSX, which needs a dependency decision).

**P1-6a Automation surface (Tasker-style check-ins)** —
`docs/superpowers/plans/2026-12-25-p1-6-automation-surface.md` (iOS App
Intents folded into P0-2; read-only API/MCP split out as P1-6b). Next after
this: **P1-6b API/MCP** or **P0-2 iOS parity** (macOS gate).
