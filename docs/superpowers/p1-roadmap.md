# P1 roadmap (post-P0 competitor gaps)

Source: `docs/competitor-gap-audit-2026-12-23.md`, P1 table. Each item gets its
own plan; each plan produces working, testable software on its own.

| # | Item | Plan | Verification host |
| --- | --- | --- | --- |
| 8 | Standalone mood & journaling | `docs/superpowers/plans/2026-12-24-p1-mood-journaling.md` (ready) | Linux |
| 9 | Automation surface (Shortcuts/App Intents, Tasker, read-only API/MCP) | to write | Linux + device |
| 10 | Real challenge journeys / self-rewards | to write | Linux |
| 14 | Routine-runner depth (voice, per-step durations, context notes) | to write | Linux + device |
| 11 | Health metric breadth | to write | Linux + device |
| 5 | Habits + one-off to-dos + calendar | to write | Linux |
| 7 | Location reminders | to write | Linux + device |
| 12 | Wearables (Watch / Wear OS) | to write | macOS + device |
| 13 | Guided programs / coaching | to write | Linux |
| 15 | Opt-in social accountability | to write | backend decision first |

Ordering rationale: item 8 is the first plan because it is entirely verifiable
on this Linux host and builds on data NowPill already stores. Items 9, 10 and 14
are the next highest-leverage P1 additions. Items 12 and 15 need platform or
backend decisions before a concrete plan can be written.
