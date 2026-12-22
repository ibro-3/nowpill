# M3E Spike Decision (Phase 1)

Date: 2026-11-22 · Package evaluated: `material_3_expressive` 1.2.3 (pinned exact)

## Verdict: ADOPT (hybrid route, as planned)

Evaluated the package source + example gallery structure in
`~/.pub-cache/hosted/pub.dev/material_3_expressive-1.2.3/`.

### Why adopt
- Faithful M3 Expressive implementation: 44 components, spring press feedback,
  shape morphing, state layers, focus rings, shared haptics.
- Foundations are complete and well-architected:
  - `M3EThemeData` / `M3ETheme` / `M3EThemeScope`: adaptive light/dark with
    `deriveDarkTemplate`, controller-based overrides, dynamic color host.
  - `M3ETypography`: full baseline + emphasized M3E type scales (30 styles),
    static & variable token tables, per-role variable-font axis config.
  - `M3EMotion` + `M3ESpring`: published M3E spring tokens (matches `motor`'s
    `MaterialSpringMotion` values).
  - Shape system bridges `material_new_shapes` (pill, cookie, clover, burst…).
- Built on the official stack: `material_ui` ^1.11.1, `motor` ^1.1.0,
  `material_new_shapes` ^1.0.0, `dynamic_color` ^2.1.0 — same deps we planned.
- Some components honor `MediaQuery.disableAnimations` (sheets, carousel);
  our `MotionScope` publishes it app-wide for reduce-motion.

### Adopted components (Phase 1)
`M3ETheme` (adaptive host), `M3EAppBar.top`, `M3ENavigationBar`,
`M3ENavigationRail`, `M3EIconButton`, `M3ECard`, `M3ESegmentedButton`,
`M3ESwitch`, `M3EShapeContainer`, `M3EIcons`, `M3ETooltip` (via icon buttons).

### Adopted since (originally reserved)
`M3EBottomSheet` (habit/vacation editors), `M3EButton`/`M3EButtonGroup`
(dialogs and filter chips), `M3ETextField`, `M3ECheckbox`,
`M3EDatePicker`/`M3ETimePicker`, `M3EDialog`, `M3ESnackbar`, `M3EFab`,
`M3ELoadingIndicator` — all in use across `lib/` now.

### Hand-built signatures (unchanged from plan)
Check-pill morph, heatmap cells, spring progress ring, token wallet,
celebrations — built on `motor` springs + `material_new_shapes` morphs via
`AppMotion`/`MotionTokens`.

### Integration notes / gotchas discovered
1. `M3EMaterialApp` owns its navigator (no `routerConfig`) → we use
   `MaterialApp.router` + inner adaptive `M3ETheme` instead. `M3ETheme.of`
   reads the same `M3EThemeScope`, so components resolve identically.
2. Do NOT bake `onSurface` into typography (`withColor`) — derived dark
   templates keep the light color and go dark-on-dark. Leave color unset;
   `M3EResolvedTheme`'s `DefaultTextStyle` + the `textTheme` getter handle it.
3. `M3EThemeData` constructor has no `fontFamily` param — apply the family via
   `typography.apply(fontFamily: ...)` (and `copyWith(fontFamily:)` if needed).
4. Nunito exposes only `wght`: use static token tables
   (`M3ETypography.material3()`), never `M3ETypeScaleMode.variable` or
   `M3EVariableFontConfig` (they emit GRAD/ROND/opsz for Roboto Flex).
5. `M3EIconButton` tooltips use `M3ETooltip` + `Semantics`, not Material
   `Tooltip` → tests find buttons via `find.bySemanticsLabel(...)`.
6. `pumpAndSettle` never settles with M3E springs/indicators running → tests
   use bounded `pump(duration)` sequences.
7. Settings route can be entered directly (deep link) → back button uses
   `context.canPop()` with `context.go(today)` fallback.

### Fallback (if the package regresses)
All adopted components have direct `material_ui` equivalents; motion tokens
come from `motor` (official values) and shapes from `material_new_shapes`, so
a swap would not touch feature logic — only widget constructors.

## Retest: `material_3_expressive` 1.2.5 + `motor` 2.0.0 (2026-12-22)

Retested the pin at `material_3_expressive` 1.2.5 (which moves to
`motor ^2.0.0`, `material_ui ^1.13.0`, `cupertino_ui ^1.1.8`). `flutter pub get`
resolved; `pubspec.yaml` now pins 1.2.5 and `motor: ^2.0.0`.

### API fallout found and fixed
1. **Breaking (M3E 1.2.5):** `M3EColorScheme.emphasis` / `onEmphasis` were
   removed (upstream says use `primary` / `onPrimary`). `lib/` had no usage;
   only `test/core/soul_illustration_test.dart` listed the two roles in its
   allowed-role set, so they were dropped there (`primary`/`onPrimary` were
   already listed).
2. **Deprecations (motor 2.0):** `SequenceMotionController` and
   `MotionSequence` are deprecated in favor of the track stack
   (`TrackController` + `Track` + `TrackStep`), and deprecation infos fail the
   analyze gate. Migrated the only two one-shot sequences:
   - `CheckPill` spin (`lib/core/widgets/check_pill.dart`)
   - nav icon wiggle (`lib/features/shell/app_shell.dart`)

   Both now use a single static `Track<double>` and a `TrackController` with
   `velocityTracking: off` (these are programmatic one-shots: jumping back to 0
   must not seed the next play with momentum). The same `MotionTokens` springs
   are passed on each step; no new durations or curves were introduced.

### motor 2.0 behavior notes
2.0 changes defaults without compile errors: springs `snapToEnd` by default,
manual value sets now feed velocity tracking, directional converters report
`reverse`/`dismissed`, and curve velocities are no longer 4× too large. The
full suite passed unchanged (1165 tests) with no retuning; the two migrated
controllers explicitly opt out of velocity tracking as noted above.

### Verification
- `flutter analyze`: clean (no issues).
- `flutter test`: all 1165 tests pass.
- Perf suite on `emulator-5554` (Android API 37 x86_64, debug,
  `flutter drive --no-dds` with `--flavor github`): all five scenarios within
  the 32ms p90 build budget — celebration 7.05ms, heatmap entrance 18.81ms,
  shared-axis tab switch 6.38ms, container transform 12.44ms, stats chart
  draw-on 9.64ms (rasterizer ~0ms throughout).

Runner note: with Android product flavors, `flutter drive` needs
`--flavor github`; without it the Gradle build succeeds but the tool cannot
find the APK.

## Riverpod codegen + Drift data classes (Phase 4 finding)

`riverpod_generator` 4.0.10 (via `analyzer_buffer` 0.3.4) **cannot resolve
Drift's part-file data classes** (`Habit`, `HabitCheckins`, `ChatNote`,
`VacationPeriod`, …) as provider value types — it reports
`Invalid provider type: the return type … could not be resolved` because the
type resolves to `InvalidType` in the generator's analysis context. Classes
defined in a main library file (e.g. `AppDatabase`) or generated by freezed
(e.g. `RecurrenceRule`) resolve fine; only Drift's `part`-file row classes fail.

**Workaround:** hand-write the providers whose value type is a Drift row class
(`StreamProvider<List<Habit>>`, `StreamProvider.family<List<HabitCheckin>, int>`,
`Provider<List<ChatNote>>`, …). Keep `@riverpod`/`@Riverpod` codegen for notifiers
and providers returning plain Dart types. See
`lib/features/habits/habit_providers.dart`. Revisit if a future
riverpod_generator/analyzer_buffer release fixes part-file resolution.

**Revisit (2026-11-27):** checked again at `riverpod_generator` 4.0.10 (latest
resolvable), `riverpod_analyzer_utils` 1.0.0 and `analyzer_buffer` 0.3.4 —
`flutter pub outdated` reports no newer version of any of them. A minimal
annotated provider returning `Stream<List<Habit>>` still fails with
"Invalid provider type: the return type … could not be resolved", and routing
the row type through a `typedef` alias does not help. The hand-written
providers remain the workaround; revisit only when the upstream generator
ships a fix.

Also note: the generator strips a trailing `Notifier` from class-based provider
names — `RoutineFilterNotifier` generates `routineFilterProvider` (not
`routineFilterNotifierProvider`).
