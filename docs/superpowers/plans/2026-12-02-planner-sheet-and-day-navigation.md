> **Status: superseded** - the Today week-day carousel it describes was removed in v0.40. Kept for history.

# Planner Sheet + Day Navigation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Turn the Planner into a month-only bottom sheet and make Today a date-addressable, editable dashboard with a week-day carousel.

**Architecture:** A single Riverpod `selectedDayProvider` holds an optional picked date; Today derives everything from it (view model, check-in dates, task completion). The planner becomes a modal sheet that only selects a date. A week-day `PageView` carousel under the Today app bar gives quick day switching.

**Tech Stack:** Flutter, Riverpod, go_router, Drift, M3E (`material_3_expressive`), intl, `flutter_test`.

**Spec:** `docs/superpowers/specs/2026-12-02-planner-sheet-and-day-navigation-design.md`

## Global Constraints

- Keep the navigation bar / rail visible; the planner is a modal sheet, not a route.
- Respect `weekStartsOnMonday` / locale `firstWeekdayOf`.
- Use date-only local arithmetic (`formatDate`, `dateOnly`, `daysBetween`); never `Duration.inDays` for calendar math.
- Task completion for a picked day passes noon-local: `DateTime(y, m, d, 12)`.
- Habit check-ins use `formatDate(selectedDay)`.
- Keep all 4 ARBs (`en`, `es`, `pt`, `ar`) in sync; run `flutter gen-l10n`.
- `flutter analyze` clean, `dart format` clean, full `flutter test` green.
- `/planner` deep links must resolve to `/today` (no 404).

## Review Focus

- **Midnight rollover:** app left open across midnight with no pick must show the new day (provider stores `null`, not a snapshot).
- **UTC shift:** completing a task for a past day must record that local day (`complete(at: noon-local)`), not the previous UTC day.
- **Locale week start:** carousel and month grid must start on Sunday or Monday per settings/locale.
- **Future day:** viewing/checking a future day must not crash or mislabel overdue items.
- **Quit habits / empty days:** quit habits are never "due"; days with nothing render without errors.
- **DST:** week/month stepping must use date-only helpers so 23/25-hour days do not drift.

---

### Task 1: Date-only helper + selected-day provider

**Files:**
- Modify: `lib/domain/date_utils.dart` (add `dateOnly`)
- Create: `lib/features/today/selected_day.dart`
- Test: `test/features/selected_day_test.dart`

**Interfaces:**
- Produces: `DateTime dateOnly(DateTime day)`
- Produces: `final selectedDayProvider = NotifierProvider<SelectedDayNotifier, DateTime?>(SelectedDayNotifier.new);`
- Produces: `final selectedDayValueProvider = Provider<DateTime>((ref) => ref.watch(selectedDayProvider) ?? dateOnly(DateTime.now()));`
- Produces: `final isViewingTodayProvider = Provider<bool>((ref) => ref.watch(selectedDayProvider) == null);`
- Produces: `class SelectedDayNotifier extends Notifier<DateTime?> { DateTime? build(); void select(DateTime day); void resetToToday(); }`

- [x] **Step 1: Write the failing test**

```dart
// test/features/selected_day_test.dart
void main() {
  test('defaults to the real today and isViewingToday is true', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(selectedDayProvider), isNull);
    expect(c.read(isViewingTodayProvider), isTrue);
    expect(formatDate(c.read(selectedDayValueProvider)),
        formatDate(DateTime.now()));
  });

  test('select stores a date-only value and reset returns to today', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(selectedDayProvider.notifier).select(DateTime(2026, 11, 29, 15, 30));
    expect(c.read(selectedDayProvider), DateTime(2026, 11, 29));
    expect(c.read(isViewingTodayProvider), isFalse);
    c.read(selectedDayProvider.notifier).resetToToday();
    expect(c.read(selectedDayProvider), isNull);
    expect(c.read(isViewingTodayProvider), isTrue);
  });
}
```

- [x] **Step 2: Run it and verify it fails**

Run: `flutter test test/features/selected_day_test.dart`
Expected: FAIL — `dateOnly`, `selectedDayProvider`, etc. undefined.

- [x] **Step 3: Implement**

Add to `date_utils.dart`:

```dart
/// Strips the time components, returning local midnight for [day].
DateTime dateOnly(DateTime day) => DateTime(day.year, day.month, day.day);
```

Create `selected_day.dart` with the provider, notifier, and the two derived providers above. `select` stores `dateOnly(day)`; `resetToToday` sets `null`.

- [x] **Step 4: Run it and verify it passes**

Run: `flutter test test/features/selected_day_test.dart`
Expected: PASS (2 tests).

- [x] **Step 5: Commit**

```bash
git add lib/domain/date_utils.dart lib/features/today/selected_day.dart test/features/selected_day_test.dart
git commit -m "feat: add selected-day provider and date-only helper"
```

---

### Task 2: Today view model + app-bar date follow the selected day

**Files:**
- Modify: `lib/features/today/today_providers.dart`
- Modify: `lib/features/today/today_screen.dart` (build/subtitle)
- Test: `test/features/today_screen_test.dart` (add)

**Interfaces:**
- Consumes: `selectedDayValueProvider`, `isViewingTodayProvider`, `selectedDayProvider.notifier`
- Produces: Today renders for `selectedDay`; app-bar subtitle = `AppFormat.weekdayDay(selectedDay, locale)`.

- [x] **Step 1: Write the failing test**

Add to `today_screen_test.dart` (uses existing `wrap`/`pumpScreen` helpers):

```dart
testWidgets('app bar date follows the selected day', (tester) async {
  final c = ProviderContainer(overrides: [
    appDatabaseProvider.overrideWithValue(db),
  ]);
  c.read(selectedDayProvider.notifier).select(DateTime(2026, 11, 29));
  await tester.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: wrap(const TodayScreen()),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  final label = AppFormat.weekdayDay(
    DateTime(2026, 11, 29),
    Localizations.localeOf(tester.element(find.byType(TodayScreen))).toLanguageTag(),
  );
  expect(find.text(label), findsWidgets);
  expect(find.text('Today'), findsWidgets); // reset affordance
});
```

(If `wrap` already creates its own `ProviderScope`, instead add an optional `selectedDay` parameter to `wrap` and pass `selectedDayProvider.overrideWith(...)`; keep the existing helper signature working.)

- [x] **Step 2: Run it and verify it fails**

Run: `flutter test test/features/today_screen_test.dart --plain-name "app bar date follows the selected day"`
Expected: FAIL — date text not found.

- [x] **Step 3: Implement**

- `today_providers.dart`: `final day = ref.watch(selectedDayValueProvider);` and pass `now: day`.
- `today_screen.dart`: in `build`, `final selectedDay = ref.watch(selectedDayValueProvider); final isToday = ref.watch(isViewingTodayProvider);`
- Replace `final now = DateTime.now();` with `final now = selectedDay;` (keeps `_Header`/subtitle on the picked day).
- Subtitle already uses `now`; it now reads the picked day.
- Add a Today reset control (see Task 4 for placement) that calls `ref.read(selectedDayProvider.notifier).resetToToday()`.

- [x] **Step 4: Run it and verify it passes**

Run: `flutter test test/features/today_screen_test.dart`
Expected: PASS (all existing + new).

- [x] **Step 5: Commit**

```bash
git add lib/features/today/today_providers.dart lib/features/today/today_screen.dart test/features/today_screen_test.dart
git commit -m "feat: render Today for the selected day"
```

---

### Task 3: Today mutations write to the selected day

**Files:**
- Modify: `lib/features/today/today_screen.dart` (`_logRelapse`, `_toggleTask`, `_toggleHabit`, `_addAmount`, `_removeAmount`, `_completeGoal`, `_celebrateIfMilestone`, vacation banner key)
- Test: `test/features/today_screen_test.dart` (add)

**Interfaces:**
- Consumes: `selectedDayValueProvider`
- Produces: check-ins use `formatDate(selectedDay)`; `taskRepository.complete(id, at: DateTime(y,m,d,12))`.

- [x] **Step 1: Write the failing test**

```dart
testWidgets('habit check-in records against the selected day', (tester) async {
  final habits = HabitRepository(db);
  final id = await habits.create(name: 'Read', color: 0xFF5B8DEF, iconKey: 'book');
  final past = DateTime(2026, 11, 29);
  // pump with selectedDayProvider overridden to `past`
  // tap the habit check control
  // then:
  final checkins = await habits.getCheckins(id);
  expect(checkins.map((c) => c.date), contains(formatDate(past)));
});
```

- [x] **Step 2: Run it and verify it fails**

Run: `flutter test test/features/today_screen_test.dart --plain-name "habit check-in records against the selected day"`
Expected: FAIL — check-in is written to today's key.

- [x] **Step 3: Implement**

In every mutation method, read `final day = ref.read(selectedDayValueProvider);` and replace `formatDate(DateTime.now())` with `formatDate(day)`. In `_toggleTask`, call `repo.complete(task.id, at: DateTime(day.year, day.month, day.day, 12))`. In `_celebrateIfMilestone`, pass `today: day` to `replayStreak`. Vacation banner uses `formatDate(day)`.

- [x] **Step 4: Run it and verify it passes**

Run: `flutter test test/features/today_screen_test.dart`
Expected: PASS.

- [x] **Step 5: Commit**

```bash
git add lib/features/today/today_screen.dart test/features/today_screen_test.dart
git commit -m "feat: record check-ins and completions on the selected day"
```

---

### Task 4: Week-day carousel

**Files:**
- Create: `lib/features/planner/planner_activity.dart`
- Create: `lib/features/today/widgets/week_day_carousel.dart`
- Modify: `lib/features/today/today_screen.dart` (insert carousel + Today reset)
- Test: `test/features/week_day_carousel_test.dart`

**Interfaces:**
- Produces: `bool habitIsDueOn(Habit habit, DateTime day)` and `Set<String> taskDueDays(List<Task> tasks)` in `planner_activity.dart`.
- Produces: `class WeekDayCarousel extends StatefulWidget { const WeekDayCarousel({required this.selectedDay, required this.firstWeekday, required this.onSelect, required this.hasActivity, super.key}); final DateTime selectedDay; final int firstWeekday; final ValueChanged<DateTime> onSelect; final bool Function(DateTime day) hasActivity; }`

- [x] **Step 1: Write the failing test**

```dart
testWidgets('carousel shows 7 days and reports the tapped day', (tester) async {
  DateTime? picked;
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: WeekDayCarousel(
      selectedDay: DateTime(2026, 11, 29),
      firstWeekday: DateTime.monday,
      onSelect: (d) => picked = d,
      hasActivity: (_) => false,
    )),
  ));
  await tester.pump();
  expect(find.byType(WeekDayChip), findsNWidgets(7));
  await tester.tap(find.text('29').first);
  expect(picked, DateTime(2026, 11, 29));
});
```

- [x] **Step 2: Run it and verify it fails**

Run: `flutter test test/features/week_day_carousel_test.dart`
Expected: FAIL — widget undefined.

- [x] **Step 3: Implement**

`WeekDayCarousel` uses a `PageController(initialPage: 1000)` anchored at `startOfWeek(dateOnly(DateTime.now()), firstWeekday: firstWeekday)`. Page `p` renders the week `base + (p - 1000) * 7`; each of 7 `WeekDayChip`s shows `DateFormat.E(locale)` + day number, filled when selected, outlined when real today, dot when `hasActivity(day)`. `onPageChanged` updates state; `didUpdateWidget` animates to the selected week when it changes externally. `WeekDayChip` is a public widget so the test can count it.

Insert in `today_screen.dart` directly after the app-bar sliver:
```dart
SliverToBoxAdapter(child: Row(children: [
  Expanded(child: WeekDayCarousel(...)),
  if (!isToday) Padding(padding: const EdgeInsets.only(right: 12),
    child: M3EButton.tonal(onPressed: reset, child: Text(l10n.plannerToday))),
])),
```
`hasActivity` = `taskDueDays(tasks).contains(formatDate(day)) || habits.any((h) => habitIsDueOn(h, day))`.

- [x] **Step 4: Run it and verify it passes**

Run: `flutter test test/features/week_day_carousel_test.dart`
Expected: PASS.

- [x] **Step 5: Commit**

```bash
git add lib/features/planner/planner_activity.dart lib/features/today/widgets/week_day_carousel.dart lib/features/today/today_screen.dart test/features/week_day_carousel_test.dart
git commit -m "feat: add week-day carousel to Today"
```

---

### Task 5: Month-only planner bottom sheet

**Files:**
- Create: `lib/features/planner/planner_sheet.dart`
- Delete: `lib/features/planner/planner_screen.dart`
- Delete: `test/features/planner_screen_test.dart`
- Test: `test/features/planner_sheet_test.dart`

**Interfaces:**
- Produces: `Future<bool> showPlannerSheet(BuildContext context)` — returns `true` when a day was picked.
- Produces: `class PlannerSheet extends ConsumerStatefulWidget`.
- Consumes: `selectedDayProvider`, `habitIsDueOn`, `taskDueDays`.

- [x] **Step 1: Write the failing test**

```dart
testWidgets('month sheet lists the month and picks a day', (tester) async {
  final db = createTestDatabase();
  addTearDown(() async { await db.close(); });
  await tester.pumpWidget(ProviderScope(
    overrides: [appDatabaseProvider.overrideWithValue(db)],
    child: MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: Builder(builder: (context) => TextButton(
        onPressed: () => showPlannerSheet(context),
        child: const Text('open'),
      )),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  expect(find.text('December 2026'), findsWidgets); // current month label
  await tester.tap(find.text('1').first);
  await tester.pumpAndSettle();
  expect(find.byType(PlannerSheet), findsNothing);
});
```

- [x] **Step 2: Run it and verify it fails**

Run: `flutter test test/features/planner_sheet_test.dart`
Expected: FAIL — `showPlannerSheet` undefined.

- [x] **Step 3: Implement**

`showPlannerSheet` calls `showModalBottomSheet<bool>(isScrollControlled: true, ...)`. `PlannerSheet` renders:
- drag handle + month label (`DateFormat.yMMMM(locale)`) + `M3EButton.tonal` "Today".
- weekday header from `firstWeekdayOf`.
- a `GridView.count(crossAxisCount: 7, shrinkWrap: true, physics: NeverScrollableScrollPhysics())` of cells: leading blanks `(monthStart.weekday - firstWeekday + 7) % 7`, then days; each cell shows the number, a dot when `taskDueDays(...).contains(key) || habits.any(habitIsDueOn)`, today ring, selected fill.
- `GestureDetector(onHorizontalDragEnd: ...)` shifts the month (`shiftPlannerMonth`).
- Tapping a cell: `ref.read(selectedDayProvider.notifier).select(day); Navigator.pop(context, true);`.
- "Today": `ref.read(selectedDayProvider.notifier).resetToToday(); Navigator.pop(context, true);`.

Delete `planner_screen.dart` and its test. Keep `shiftPlannerWeek`/`shiftPlannerMonth` tests by moving them into `planner_sheet_test.dart` if still used.

- [x] **Step 4: Run it and verify it passes**

Run: `flutter test test/features/planner_sheet_test.dart`
Expected: PASS.

- [x] **Step 5: Commit**

```bash
git add lib/features/planner/planner_sheet.dart test/features/planner_sheet_test.dart
git rm lib/features/planner/planner_screen.dart test/features/planner_screen_test.dart
git commit -m "feat: replace planner screen with month-only bottom sheet"
```

---

### Task 6: Wire PlannerAction, routing, and Today-tab reset

**Files:**
- Modify: `lib/features/shell/feature_placeholders.dart` (`PlannerAction`)
- Modify: `lib/core/router/app_router.dart` (remove nested planner route)
- Modify: `lib/domain/deep_link_parser.dart` (`/planner` → `/today`)
- Modify: `lib/features/shell/app_shell.dart` (`_onDestinationSelected` index 0 reset)
- Test: `test/planner_routing_test.dart`, `test/widget_test.dart` (add reset test)

**Interfaces:**
- Consumes: `showPlannerSheet`, `selectedDayProvider.notifier.resetToToday()`.
- Produces: `/today/planner` no longer matches; `/planner` maps to `/today`.

- [x] **Step 1: Write the failing test**

```dart
test('/today/planner no longer matches; /planner maps to today', () {
  final router = buildRouter();
  expect(router.configuration.findMatch(Uri.parse('/today/planner')).matches.isEmpty, isTrue);
  expect(AppDeepLinks.toRoute('/planner'), '/today');
});
```

- [x] **Step 2: Run it and verify it fails**

Run: `flutter test test/planner_routing_test.dart`
Expected: FAIL — `/today/planner` still matches / `/planner` maps to `/planner`.

- [x] **Step 3: Implement**

- `PlannerAction`: `onPressed: () async { final picked = await showPlannerSheet(context); if (picked == true) context.go(AppRoutes.today); }`.
- Remove the nested `GoRoute(path: 'planner', ...)` and the `planner_screen.dart` import.
- Remove `AppRoutes.planner` / `AppRouteNames.planner`.
- `deep_link_parser.dart`: `case 'planner': route = '/today';`.
- `app_shell.dart`: at the top of `_onDestinationSelected`, `if (index == 0) ref.read(selectedDayProvider.notifier).resetToToday();`.
- Update `widget_test.dart` with a test that selects a past day, taps the Today nav destination, and asserts `isViewingTodayProvider` is true.

- [x] **Step 4: Run it and verify it passes**

Run: `flutter test test/planner_routing_test.dart test/widget_test.dart`
Expected: PASS.

- [x] **Step 5: Commit**

```bash
git add lib/features/shell/feature_placeholders.dart lib/core/router/app_router.dart lib/domain/deep_link_parser.dart lib/features/shell/app_shell.dart test/planner_routing_test.dart test/widget_test.dart
git commit -m "feat: open planner as a sheet and reset Today on tab tap"
```

---

### Task 7: l10n cleanup + full verification + runtime

**Files:**
- Modify: `lib/l10n/app_{en,es,pt,ar}.arb` (remove `plannerWeekView`/`plannerMonthView` + their `@` blocks)
- Regenerate: `lib/l10n/generated/*`
- Test: full suite + emulator

**Interfaces:** none new.

- [x] **Step 1: Remove the now-unused keys**

Delete `plannerWeekView`, `plannerMonthView`, `@plannerWeekView`, `@plannerMonthView` from all 4 ARBs. Run `flutter gen-l10n`.

- [x] **Step 2: Run the full verification**

```bash
flutter analyze
dart format --output=none --set-exit-if-changed lib test
flutter test
```
Expected: analyze clean, format clean, all tests pass.

- [x] **Step 3: Runtime verification on the emulator**

```bash
flutter build apk --debug --flavor github
adb install -r build/app/outputs/flutter-apk/app-github-debug.apk
```
Then confirm via `uiautomator dump` + screenshots:
- Planner opens as a sheet; month label present; no Week/Month toggle.
- Tapping a day closes the sheet and Today's subtitle changes to that date.
- The week carousel shows 7 chips; tapping one changes the day.
- "Today" resets the date.
- A habit check-in on a past day writes that date (query via a debug test or UI).
- Light and dark backgrounds are correct.

- [x] **Step 4: Commit**

```bash
git add lib/l10n lib/l10n/generated
git commit -m "chore: remove unused planner view labels"
```

---

## Execution record (2026-12-02)

All tasks executed inline. Verification:

- `flutter analyze` — no issues.
- `dart format --output=none --set-exit-if-changed lib test` — 0 changed.
- `flutter test` — 690 tests passed.
- Emulator (`emulator-5554`, 2076×2152) runtime checks:
  - Week-day carousel renders under the app bar with 7 chips, selected fill, today outline, and activity dots.
  - Planner opens as a modal month sheet (December 2026); no Week/Month toggle; nav rail visible behind the scrim.
  - Tapping Dec 1 closes the sheet, subtitle becomes "Tue, Dec 1", and the Today pill appears.
  - Check-in on Dec 1 updates progress to 1/3 on that date; tapping Today returns to Dec 2 with 0/3.
  - Horizontal swipe pages the sheet to January 2027; the sheet's Today button resets and closes.
  - Dark mode: sheet surface ~RGB(65,72,93), backdrop ~RGB(15,16,19).
- Midnight rollover: `selectedDayValueProvider` schedules a self-invalidation at the next local midnight while following the real today.

Changes are left uncommitted so they can be reviewed alongside the existing app-lock WIP.
