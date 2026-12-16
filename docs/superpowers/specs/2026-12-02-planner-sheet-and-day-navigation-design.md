> **Status: superseded** - the Today week-day carousel it describes was removed in v0.40. Kept for history.

# Planner sheet + day navigation

## Intent

Make the Today dashboard date-addressable. The Planner action opens a
month-only bottom-sheet calendar; picking a day shows that day's **editable**
dashboard in Today. A week-day carousel at the top of Today gives quick
day-to-day switching.

## Why

The planner is currently a separate full-screen week/month route. The user
wants to jump to any day and act on it inside Today, with the app-bar date
reflecting the picked day ("Wed, Dec 2" → whatever day was picked).

## Goals

- Planner becomes a modal bottom sheet, **month view only**.
- Tapping a day in the sheet opens that day in Today.
- The picked day is **editable**: habit check-ins and task completions are
  recorded against the picked date.
- Week-day carousel at the top of Today.
- Clear way back to the real today.
- App-bar date reflects the picked day.

## Non-goals

- Week view and the Week | Month toggle (removed).
- Per-day FABs / day cards inside the planner (removed; Today owns day detail).
- Read-only preview mode.
- Data-model changes (check-ins are already keyed by `yyyy-MM-dd`, and
  `TaskRepository.complete` already accepts `at:`).

## Constraints

- Keep the navigation bar / rail visible (sheet overlays, so no route).
- Respect the locale / `weekStartsOnMonday` setting.
- Keep existing l10n, themes, and tests green.
- `/planner` deep links must not 404.

## Approaches considered

1. **Selected-day provider + editable day + sheet (chosen).** One source of
   truth for the day; Today reads it everywhere it currently calls
   `DateTime.now()`; the sheet only sets it. Least duplicated state.
2. **Read-only preview.** Rejected: a day you cannot act on is confusing and
   does not match "gets u to that day in today view".
3. **Date in the route (`/today?date=`).** Rejected: more router plumbing,
   the transient sheet would have to push routes, and back-stack noise.

## Design

### State

- `selectedDayProvider` (Riverpod `Notifier<DateTime?>`):
  - `picked` is `null` by default.
  - `selectedDay => picked ?? dateOnly(DateTime.now())`.
  - `isToday => picked == null`.
  - `select(DateTime day)` stores a date-only local value.
  - `resetToToday()` sets `picked = null`.
- Because "unpicked" tracks the real clock, the dashboard follows midnight
  without a timer.
- Task completion passes noon-local (`DateTime(y, m, d, 12)`) to
  `complete(at:)` to avoid UTC day shifts; habit check-ins use
  `formatDate(selectedDay)`.

### Today

- Read `selectedDay` for: the view model, all check-in / completion writes,
  the vacation banner, the app-bar subtitle, the header greeting, and the
  quick-add base date.
- App-bar subtitle shows `AppFormat.weekdayDay(selectedDay, locale)`.
- A small **Today** pill appears beside the date when `!isToday`; tapping it
  calls `resetToToday()`.
- Tapping the **Today** nav destination also calls `resetToToday()`.
- **Week-day carousel**: seven day chips for the week containing the selected
  day, placed directly under the app bar as the first scroll content.
  - Each chip: weekday abbreviation + day number.
  - Selected day filled; real today outlined; days with scheduled items get a
    dot.
  - Horizontal swipe moves one week; tapping a chip selects that day.
  - Re-centers when the day changes elsewhere (sheet / Today pill).

### Planner sheet

- `showPlannerSheet(context)` → `showModalBottomSheet` with
  `isScrollControlled: true`, rounded top, drag handle, themed surface.
- Month grid:
  - Weekday header using the locale's first weekday.
  - Leading blanks to align the 1st.
  - Day cells: number, activity dots, today ring, selected fill.
  - Tap → `select(day)`, pop the sheet, switch to the Today branch.
- Month navigation: horizontal swipe + month label + Today button. No
  left/right buttons (consistent with the earlier decision).
- Delete `_PlannerView`, week rendering, `_ResponsiveDays`, day cards, and
  per-day FABs.
- `PlannerAction` opens the sheet instead of `pushNamed`.
- Remove the `/today/planner` route; `deep_link_parser` maps `/planner` to
  `/today`.

### Files touched

- `lib/features/today/selected_day.dart` (new provider)
- `lib/features/today/today_providers.dart`
- `lib/features/today/today_screen.dart`
- `lib/features/today/widgets/quick_add_bar.dart`
- `lib/features/today/widgets/week_day_carousel.dart` (new)
- `lib/features/planner/planner_screen.dart` → `planner_sheet.dart`
- `lib/features/shell/feature_placeholders.dart` (`PlannerAction`)
- `lib/features/shell/app_shell.dart` (Today-tab reset)
- `lib/core/router/app_router.dart` (drop planner route)
- `lib/domain/deep_link_parser.dart`
- l10n ARBs + generated files
- tests: planner sheet, selected day, today, routing, l10n readiness

## Verification

- `flutter analyze`, `dart format --set-exit-if-changed`, full `flutter test`.
- Runtime on `emulator-5554`: sheet opens and pages months; tapping a day
  closes it and updates Today's date + content; a habit check-in / task
  completion writes to the picked day; carousel switches days; Today pill
  resets; light and dark backgrounds correct.
