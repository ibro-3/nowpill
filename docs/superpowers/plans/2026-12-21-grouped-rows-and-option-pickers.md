# Grouped Rows and Option Pickers Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give NowPill one grouped-row vocabulary (M3EList-based) and one full-screen option-picker surface, adopted first in Settings and the habit editor.

**Architecture:** A thin `showAppOptionPicker<T>` helper over `M3EDialog.showFullScreen` renders `M3EList` + `M3EListItem` rows with an optional live preview and a Done action. Settings swaps its loose labels and connected button groups for grouped list runs plus picker rows; the habit editor swaps its icon/colour grids for two previewing picker rows. No new primitive is written where `material_3_expressive` already provides one.

**Tech Stack:** Flutter 3.50 / Dart 3.14, `material_3_expressive` 1.2.3, `flutter_riverpod` 3.5, `motor` 1.1, existing test stack (`flutter_test`).

**Spec:** `doc/agendula-inspiration-audit.md` (items AG1 and AG2)

## Global Constraints

- No new dependencies. Use `M3EList`, `M3EListItem`, `M3EDialog.showFullScreen`, `M3ESwitch`, `M3EIconButton` and existing NowPill tokens.
- NowPill identity unchanged: Nunito, mint/coral/amber role mapping, capsule signature, spring motion.
- Every new user-facing string goes into all four ARBs (`app_en/es/pt/ar.arb`) with an `@key.description` in English; then run `python3 tool/translation_report.py`.
- Directional radii only (`BorderRadiusDirectional`), minimum 48dp targets, M3 semantics from the underlying component (never a duplicate `Semantics` label).
- All motion reads `MotionScope`/`AppMotion`; no ad-hoc durations or curves.
- Gates after every task: `flutter analyze`; `dart format --output=none --set-exit-if-changed` on touched files; focused `flutter test`, and the full suite before handoff.

## Review Focus

- Dismissing a picker (system back or close) returns `null` and leaves the setting unchanged.
- A picker opened with an empty option list renders no rows, does not crash, and can still be dismissed.
- Preview pickers stay open on selection, update the preview, and only return a value on Done; at 2x text the dialog scrolls instead of overflowing.
- RTL and long labels: rows mirror, labels wrap or ellipsize, nothing clips.
- Screen readers: switch rows keep the adjacent title as the switch's label, and the selected picker row is distinguishable by more than colour (trailing check).

---

### Task 1: `AppOptionPicker<T>`

**Files:**
- Create: `lib/core/widgets/app_option_picker.dart`
- Test: `test/core/app_option_picker_test.dart`

**Interfaces:**
- Consumes: `M3EDialog.showFullScreen<T>` (`material_3_expressive`), `M3EList`, `M3EListItem`, `M3EButton`, `SpringSwitcher` (`lib/core/motion/spring_switcher.dart`).
- Produces:
  ```dart
  Future<T?> showAppOptionPicker<T>(
    BuildContext context, {
    required String title,
    required List<T> options,
    required T selected,
    required String Function(T option) labelOf,
    String Function(T option)? summaryOf,
    Widget Function(T option)? previewOf,
  });
  ```
  Selection rule: without `previewOf`, tapping a row pops with that option. With
  `previewOf`, tapping updates the local selection and the preview, and the
  dialog only pops with the value when the header Done action is pressed.

- [ ] **Step 1: Write the failing tests**

```dart
// test/core/app_option_picker_test.dart
import 'package:flutter_riverpod/flutter_riverpod.dart'; // only if the widget needs it
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/widgets/app_option_picker.dart';

import '../helpers/test_localizations.dart';

void main() {
  Widget wrap(Widget child, {TextDirection direction = TextDirection.ltr}) {
    return MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: Directionality(
        textDirection: direction,
        child: M3ETheme(
          data: M3EThemeData.light(),
          child: Scaffold(body: child),
        ),
      ),
    );
  }

  M3EListItem rowWithText(WidgetTester tester, String text) =>
      tester.widget<M3EListItem>(find.widgetWithText(M3EListItem, text));

  testWidgets('shows every option and marks the selected one', (tester) async {
    await tester.pumpWidget(wrap(Builder(builder: (context) => M3EButton(
      onPressed: () => showAppOptionPicker<String>(
        context,
        title: 'Theme',
        options: const ['system', 'light', 'dark'],
        selected: 'light',
        labelOf: (option) => option,
      ),
      child: const Text('Open'),
    ))));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('system'), findsOneWidget);
    expect(find.text('light'), findsOneWidget);
    expect(find.text('dark'), findsOneWidget);
    expect(rowWithText(tester, 'light').selected, isTrue);
    expect(rowWithText(tester, 'system').selected, isFalse);
    // Selected is visual only in M3EListItem, so the check carries meaning too.
    expect(
      find.descendant(
        of: find.widgetWithText(M3EListItem, 'light'),
        matching: find.byIcon(M3EIcons.check),
      ),
      findsOneWidget,
    );
  });

  testWidgets('tapping an option returns it', (tester) async {
    Future<String?>? result;
    await tester.pumpWidget(wrap(Builder(builder: (context) => M3EButton(
      onPressed: () => result = showAppOptionPicker<String>(
        context,
        title: 'Theme',
        options: const ['system', 'light', 'dark'],
        selected: 'system',
        labelOf: (option) => option,
      ),
      child: const Text('Open'),
    ))));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('dark'));
    await tester.pumpAndSettle();

    expect(await result, 'dark');
  });

  testWidgets('a preview picker stays open, previews and confirms', (
    tester,
  ) async {
    Future<String?>? result;
    await tester.pumpWidget(wrap(Builder(builder: (context) => M3EButton(
      onPressed: () => result = showAppOptionPicker<String>(
        context,
        title: 'Theme',
        options: const ['system', 'light', 'dark'],
        selected: 'system',
        labelOf: (option) => option,
        previewOf: (option) => Text('preview-$option'),
      ),
      child: const Text('Open'),
    ))));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('dark'));
    await tester.pumpAndSettle();

    expect(find.text('preview-dark'), findsOneWidget);
    expect(find.byType(M3EFullScreenDialog), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(await result, 'dark');
  });

  testWidgets('dismissing returns null', (tester) async {
    Future<String?>? result;
    // ... same host, no preview
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    Navigator.of(tester.element(find.byType(M3EFullScreenDialog))).pop();
    await tester.pumpAndSettle();

    expect(await result, isNull);
  });

  testWidgets('an empty option list renders no rows and no crash', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(Builder(builder: (context) => M3EButton(
      onPressed: () => showAppOptionPicker<String>(
        context,
        title: 'Theme',
        options: const <String>[],
        selected: '',
        labelOf: (option) => option,
      ),
      child: const Text('Open'),
    ))));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.byType(M3EListItem), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('survives 2x text, RTL and a long label', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(wrap(
      Builder(builder: (context) => M3EButton(
        onPressed: () => showAppOptionPicker<String>(
          context,
          title: 'Theme',
          options: const [
            'A very long option label that must wrap or ellipsize somewhere',
            'Short',
          ],
          selected: 'Short',
          labelOf: (option) => option,
        ),
        child: const Text('Open'),
      )),
      direction: TextDirection.rtl,
    ));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `flutter test test/core/app_option_picker_test.dart`
Expected: FAIL with "Error: Couldn't resolve the package 'nowpill' import ... app_option_picker.dart" (file does not exist yet).

- [ ] **Step 3: Implement `showAppOptionPicker<T>`**

In `lib/core/widgets/app_option_picker.dart`:

- `showAppOptionPicker` returns `M3EDialog.showFullScreen<T>(context, title: title, body: _OptionPickerBody<T>(...), action: previewOf == null ? null : Builder(builder: (dialogContext) => M3EButton.text(onPressed: () => Navigator.of(dialogContext).pop(selection.value), child: Text(MaterialLocalizations.of(dialogContext).okButtonLabel))))`.
  Keep the Done label out of the ARBs: reuse the platform's OK label, or `l10n.done` if it already exists.
- `showAppOptionPicker` creates `final selection = ValueNotifier<T>(selected);` and disposes it when the dialog future completes (`unawaited(future.whenComplete(selection.dispose))` or an async wrapper). `_OptionPickerBody<T>` owns `late T _current = widget.selected`, and on tap calls `setState(() => _current = option)` plus `widget.onSelected(option)`, which writes `selection.value`. Done reads `selection.value`, so it always confirms the latest tap.
- Body: `ListView(padding: const EdgeInsets.all(16), children: [M3EList(itemCount: options.length, itemBuilder: (context, index) { final option = options[index]; final isSelected = option == _current; return M3EListItem(headline: labelOf(option), supportingText: summaryOf?.call(option), selected: isSelected, trailing: isSelected ? const Icon(M3EIcons.check) : null, onTap: () { setState(() => _current = option); if (previewOf == null) Navigator.of(context).pop(option); }); }), if (previewOf != null) ...[const SizedBox(height: 24), SpringSwitcher(switchKey: _current, child: previewOf!(_current))]] )`.
- Empty options: `M3EList(itemCount: 0, ...)` must render nothing; guard `_current` usage inside the preview with `options.isEmpty ? const SizedBox.shrink() : ...` so the preview never reads a non-existent selection.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `flutter test test/core/app_option_picker_test.dart`
Expected: all 6 tests PASS. If the 2x/RTL test overflows, make the body scroll (it already is a ListView) and let `M3EListItem` wrap; do not shrink text.

- [ ] **Step 5: Commit**

```bash
git add lib/core/widgets/app_option_picker.dart test/core/app_option_picker_test.dart
git commit -m "feat(core): add full-screen option picker with live preview"
```

---

### Task 2: Settings grouped runs and theme/language pickers

**Files:**
- Modify: `lib/features/settings/settings_screen.dart` (appearance section: the theme label + `ConnectedChoiceGroup<AppThemeMode>`, `SettingsSwitchRow` for dynamic color, language label + `ConnectedChoiceGroup<String>`, around lines 499–560)
- Test: `test/settings_and_layout_test.dart`

**Interfaces:**
- Consumes: `showAppOptionPicker` from Task 1, `M3EList`, `M3EListItem`, `M3ESwitch`.
- Produces: private helpers in the Settings state (or top-level in the file):
  ```dart
  String _themeLabel(AppLocalizations l10n, AppThemeMode mode);
  String _languageLabel(AppLocalizations l10n, String? localeCode);
  ```

- [ ] **Step 1: Write the failing test**

```dart
testWidgets('the theme row opens the picker and applies a choice', (
  tester,
) async {
  tester.view.physicalSize = const Size(900, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await boot(tester);
  await tester.tap(find.bySemanticsLabel('Settings').first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));

  // The switch keeps its adjacent title as its spoken label.
  expect(find.bySemanticsLabel('Dynamic color'), findsWidgets);

  await tester.tap(find.text('Theme'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));

  expect(find.text('Dark'), findsOneWidget);
  await tester.tap(find.text('Dark'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));

  final prefs = await SharedPreferences.getInstance();
  expect(prefs.getString('settings.themeMode'), 'dark');
});
```

Also extend the existing "Settings screen opens" test with
`expect(find.byType(M3EList), findsWidgets);`.

- [ ] **Step 2: Run it to verify it fails**

Run: `flutter test test/settings_and_layout_test.dart --plain-name "the theme row opens the picker"`
Expected: FAIL - `find.text('Theme')` exists but tapping it changes nothing (no dialog), so `find.text('Dark')` finds nothing.

- [ ] **Step 3: Implement**

In the appearance `SettingsCard`, replace the theme label + connected group with a grouped run:

```dart
M3EList(
  itemCount: 3,
  // Inside M3EList taps are mediated by the list, not the row.
  onTap: (index) async {
    switch (index) {
      case 0:
        final picked = await showAppOptionPicker<AppThemeMode>(
          context,
          title: l10n.settingsTheme,
          options: AppThemeMode.values,
          selected: settings.themeMode,
          labelOf: (mode) => _themeLabel(l10n, mode),
        );
        if (picked != null) await notifier.setThemeMode(picked);
      case 1:
        await notifier.setDynamicColor(!settings.dynamicColor);
      default:
        final picked = await showAppOptionPicker<String>(
          context,
          title: l10n.settingsLanguage,
          options: const ['system', 'en', 'es', 'pt', 'ar'],
          selected: settings.localeCode ?? 'system',
          labelOf: (code) => code == 'system'
              ? l10n.languageSystem
              : _languageLabel(l10n, code),
        );
        if (picked != null) {
          await notifier.setLocaleCode(picked == 'system' ? null : picked);
        }
    }
  },
  itemBuilder: (context, index) => switch (index) {
    0 => M3EListItem(
      headline: l10n.settingsTheme,
      trailingText: _themeLabel(l10n, settings.themeMode),
      trailing: const Icon(M3EIcons.chevron_right),
    ),
    1 => M3EListItem(
      headline: l10n.dynamicColor,
      supportingText: l10n.dynamicColorDesc,
      trailing: Semantics(
        label: l10n.dynamicColor,
        child: M3ESwitch(
          value: settings.dynamicColor,
          onChanged: notifier.setDynamicColor,
        ),
      ),
    ),
    _ => M3EListItem(
      headline: l10n.settingsLanguage,
      trailingText: _languageLabel(l10n, settings.localeCode),
      trailing: const Icon(M3EIcons.chevron_right),
    ),
  },
)
```

Notes the implementer cannot infer:
- Keep the `SettingsCard` wrapper and the section header; only its contents change.
- `M3EList`'s default outer/inner radii and 2dp gap are the expressive values - do not override them.
- The dynamic-color row keeps `Semantics(label: …)` because `M3ESwitch` has no label parameter (same reason as `SettingsSwitchRow`).
- Do not touch the motion section: two options are a segmented group, not a picker.

- [ ] **Step 4: Run the focused tests**

Run: `flutter test test/settings_and_layout_test.dart`
Expected: PASS, including the pre-existing motion-persistence and 2x-text tests.

- [ ] **Step 5: Commit**

```bash
git add lib/features/settings/settings_screen.dart test/settings_and_layout_test.dart
git commit -m "feat(settings): grouped appearance rows with theme and language pickers"
```

---

### Task 3: Habit editor icon and colour pickers

**Files:**
- Modify: `lib/features/habits/habit_editor_sheet.dart` (icon and colour sections, around lines 437–465)
- Test: `test/features/habit_editor_v11_test.dart`

**Interfaces:**
- Consumes: `showAppOptionPicker` (Task 1), `kHabitIcons`, `kHabitColors`, `habitIconLabel`.
- Produces: private `Widget _previewBadge(String iconKey, int color)` in the editor state, reused by both pickers and the editor header.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('the icon row opens a previewing picker', (tester) async {
  await pumpForm(tester);

  await tester.tap(find.text('Icon'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));

  Finder rows() => find.descendant(
    of: find.byType(M3EFullScreenDialog),
    matching: find.byType(M3EListItem),
  );
  expect(rows(), findsNWidgets(kHabitIcons.length));
  expect(find.byKey(const ValueKey('option-preview')), findsOneWidget);

  await tester.tap(rows().at(1));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));

  expect(tester.widget<M3EListItem>(rows().at(1)).selected, isTrue);
  expect(tester.takeException(), isNull);
});

testWidgets('the colour row opens a picker with all brand colours', (
  tester,
) async {
  await pumpForm(tester);

  await tester.tap(find.text('Color'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));

  expect(
    find.descendant(
      of: find.byType(M3EFullScreenDialog),
      matching: find.byType(M3EListItem),
    ),
    findsNWidgets(kHabitColors.length),
  );
});
```

- [ ] **Step 2: Run them to verify they fail**

Run: `flutter test test/features/habit_editor_v11_test.dart --plain-name "the icon row opens"`
Expected: FAIL - no `M3EFullScreenDialog` / no `M3EListItem` rows.

- [ ] **Step 3: Implement**

Replace the icon grid (`SectionLabel(l10n.icon, theme)` + the `_IconChoice` row) with:

```dart
M3EListItem(
  headline: l10n.icon,
  leading: _previewBadge(_iconKey, _color),
  trailing: const Icon(M3EIcons.chevron_right),
  onTap: () async {
    final picked = await showAppOptionPicker<String>(
      context,
      title: l10n.icon,
      options: [for (final choice in kHabitIcons) choice.key],
      selected: _iconKey,
      labelOf: (key) => habitIconLabel(l10n, key),
      previewOf: (key) => KeyedSubtree(
        key: const ValueKey('option-preview'),
        child: _previewBadge(key, _color),
      ),
    );
    if (picked != null) setState(() => _iconKey = picked);
  },
)
```

and the colour swatch row with the same shape using `kHabitColors`,
`labelOf: (color) => Color(color).toHexLabel()`-style names only if a real
label exists; otherwise use the Material colour name helper already in
`habit_icons.dart` if present, else `'#${color.toRadixString(16).toUpperCase()}'`.
Only the `previewOf` closure wraps the badge in
`KeyedSubtree(key: const ValueKey('option-preview'), …)`; the editor header uses
`_previewBadge` without that key so exactly one preview exists per open picker.

Notes:
- Do not delete `_IconChoice` / `_ColorChoice` classes in this task unless they become unused; if they do, delete them in the same change and keep the analyzer clean.
- The editor preview must use the same `_previewBadge`, so picking an icon updates both the header and the picker preview.

- [ ] **Step 4: Run the focused tests**

Run: `flutter test test/features/habit_editor_v11_test.dart`
Expected: PASS, including the pre-existing interval/goal/quit-date tests.

- [ ] **Step 5: Commit**

```bash
git add lib/features/habits/habit_editor_sheet.dart test/features/habit_editor_v11_test.dart
git commit -m "feat(habits): previewing icon and colour pickers in the editor"
```

---

### Task 4: Verification gate

**Files:** none.

- [ ] **Step 1: Analyze**

Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 2: Format**

Run: `dart format --output=none --set-exit-if-changed lib test`
Expected: exit 0. (If a pre-existing unrelated file is unformatted, leave it and report it.)

- [ ] **Step 3: Translations**

Run: `python3 tool/translation_report.py`
Expected: `0 real pending` for es, pt and ar.

- [ ] **Step 4: Full suite**

Run: `flutter test`
Expected: all tests pass.

- [ ] **Step 5: Report**

Summarize in the handoff: what changed, the gate output, and any deferred item
(habit-list adoption of `M3EList`, widget adoption, AG3).
