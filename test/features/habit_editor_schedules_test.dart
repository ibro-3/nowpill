import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/widgets/chip_hit_area.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/habit_templates.dart';
import 'package:nowpill/features/habits/habit_editor_sheet.dart';
import 'package:nowpill/features/habits/widgets/template_picker.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Task 9: editor UI for the interval / monthly-target schedule types.
/// Picker order is Daily · Weekdays · Weekly · Monthly target · Every N days;
/// steppers are monthly 1–31 and interval 2–14, never silently coerced.
void main() {
  late AppDatabase db;
  late HabitRepository repo;

  setUp(() {
    db = createTestDatabase();
    repo = HabitRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  Widget wrap(Widget child) {
    return ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(data: M3EThemeData.light(), child: child),
      ),
    );
  }

  Future<void> pumpEditor(
    WidgetTester tester, {
    Habit? habit,
    HabitTemplate? template,
    double width = 800,
    double height = 1600,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: HabitEditorForm(habit: habit, template: template),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Finder editorForm() => find.byType(HabitEditorForm);

  Finder editorText(String text) =>
      find.descendant(of: editorForm(), matching: find.text(text));

  Future<ScrollableState> formScroller(WidgetTester tester) async {
    final vertical = find
        .descendant(of: editorForm(), matching: find.byType(Scrollable))
        .first;
    return tester.state<ScrollableState>(vertical);
  }

  Future<void> scrollTo(
    WidgetTester tester,
    Finder finder, {
    double delta = 300,
  }) async {
    await tester.scrollUntilVisible(
      finder,
      delta,
      scrollable: find
          .descendant(of: editorForm(), matching: find.byType(Scrollable))
          .first,
    );
    final scroller = await formScroller(tester);
    scroller.position.jumpTo(scroller.position.pixels);
    await tester.pump();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    // Button-group options render their label twice (resting + selected
    // morph copies), so always address the first copy.
    await scrollTo(tester, editorText(text).first);
    await tester.tap(editorText(text).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  bool saveEnabled(WidgetTester tester, String label) {
    final button = tester.widget<M3EButton>(
      find
          .ancestor(of: editorText(label), matching: find.byType(M3EButton))
          .first,
    );
    return button.onPressed != null;
  }

  Future<void> tapSave(WidgetTester tester, String label) async {
    await scrollTo(tester, editorText(label));
    await tester.tap(editorText(label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Finder stepperIcon(String valueText, IconData icon) {
    final row = find.ancestor(
      of: editorText(valueText),
      matching: find.byType(Row),
    );
    return find.descendant(of: row, matching: find.byIcon(icon));
  }

  testWidgets(
    'choosing Every 3 days shows interval stepper and saves intervalDays=3',
    (tester) async {
      await pumpEditor(tester);

      // All five picker options are offered (labels render twice in the
      // button group: resting + selected morph copies).
      for (final label in [
        'Daily',
        'Weekdays',
        'Weekly',
        'Monthly target',
        'Every N days',
      ]) {
        expect(editorText(label), findsWidgets, reason: label);
      }

      await tapText(tester, 'Every N days');
      // Default interval is 2; the stepper announces it via everyNDays(2).
      expect(editorText('Every 2 days'), findsOneWidget);

      // Stepper buttons keep a 48dp hit area (ChipHitArea pattern).
      final decrease = stepperIcon('Every 2 days', M3EIcons.remove);
      final hitArea = find.ancestor(
        of: decrease,
        matching: find.byType(ChipHitArea),
      );
      expect(hitArea, findsOneWidget);
      expect(tester.getSize(hitArea).height, 48);
      final decreaseButton = find.ancestor(
        of: decrease,
        matching: find.byType(M3EIconButton),
      );
      expect(tester.getSize(decreaseButton).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(decreaseButton).height, greaterThanOrEqualTo(48));

      await scrollTo(tester, stepperIcon('Every 2 days', M3EIcons.add));
      await tester.tap(stepperIcon('Every 2 days', M3EIcons.add));
      await tester.pump();
      expect(editorText('Every 3 days'), findsOneWidget);

      await tester.enterText(
        find
            .descendant(of: editorForm(), matching: find.byType(M3ETextField))
            .first,
        'Water plants',
      );
      await tapSave(tester, 'Add habit');

      final habits = await repo.getAll();
      expect(habits, hasLength(1));
      expect(habits.single.scheduleType, HabitScheduleType.everyNDays);
      expect(habits.single.intervalDays, 3);
      expect(habits.single.targetPerMonth, isNull);
      expect(habits.single.targetPerWeek, isNull);
      expect(habits.single.weekdays, isNull);

      await cleanup(tester);
    },
  );

  testWidgets('monthly target stepper caps at 31 and requires >= 1', (
    tester,
  ) async {
    final id = await repo.create(
      name: 'Dentist',
      color: 0xFF2DD4A8,
      scheduleType: HabitScheduleType.monthlyTarget,
      targetPerMonth: 30,
    );
    final habit = (await repo.getById(id))!;

    await pumpEditor(tester, habit: habit);

    await scrollTo(tester, editorText('30× / month'));
    expect(editorText('30× / month'), findsOneWidget);

    final increase = stepperIcon('30× / month', M3EIcons.add);
    await tester.tap(increase);
    await tester.pump();
    expect(editorText('31× / month'), findsOneWidget);

    // Capped at 31: increase is disabled, value is not coerced past it.
    final increaseAtCap = tester.widget<M3EIconButton>(
      find
          .ancestor(
            of: stepperIcon('31× / month', M3EIcons.add),
            matching: find.byType(M3EIconButton),
          )
          .first,
    );
    expect(increaseAtCap.onPressed, isNull);

    await cleanup(tester);
  });

  testWidgets(
    'monthly target below 1 blocks save with announced validation until fixed',
    (tester) async {
      final id = await repo.create(
        name: 'Museum',
        color: 0xFF2DD4A8,
        scheduleType: HabitScheduleType.monthlyTarget,
        targetPerMonth: 0,
      );
      final habit = (await repo.getById(id))!;

      await pumpEditor(tester, habit: habit);

      // Stored 0 is shown as-is (never silently coerced to 1).
      await scrollTo(tester, editorText('0× / month'));
      expect(
        editorText('Monthly target must be between 1 and 31.'),
        findsOneWidget,
      );
      // Announced via semantics (live region); the label may merge with the
      // child Text node's label, so match by pattern.
      expect(
        find.bySemanticsLabel(
          RegExp('Monthly target must be between 1 and 31'),
        ),
        findsWidgets,
      );
      expect(saveEnabled(tester, 'Save'), isFalse);

      await tester.tap(stepperIcon('0× / month', M3EIcons.add));
      await tester.pump();
      expect(editorText('1× / month'), findsOneWidget);
      expect(
        editorText('Monthly target must be between 1 and 31.'),
        findsNothing,
      );
      expect(saveEnabled(tester, 'Save'), isTrue);

      await cleanup(tester);
    },
  );

  testWidgets(
    'editing an existing every-N-days habit round-trips its anchor (createdAt)',
    (tester) async {
      final createdAt = DateTime(2026, 1, 5, 9);
      final id = await repo.create(
        name: 'Vitamins',
        color: 0xFF2DD4A8,
        scheduleType: HabitScheduleType.everyNDays,
        intervalDays: 3,
        createdAt: createdAt,
      );
      final habit = (await repo.getById(id))!;

      // Opening the editor must not blow up on the picker selection and
      // must present the stored interval.
      await pumpEditor(tester, habit: habit);
      await scrollTo(tester, editorText('Every 3 days'));
      expect(editorText('Every 3 days'), findsOneWidget);

      // Name-only edit: schedule and anchor stay untouched.
      await tester.enterText(
        find
            .descendant(of: editorForm(), matching: find.byType(M3ETextField))
            .first,
        'Vitamins D',
      );
      await tapSave(tester, 'Save');

      final saved = (await repo.getById(id))!;
      expect(saved.name, 'Vitamins D');
      expect(saved.scheduleType, HabitScheduleType.everyNDays);
      expect(saved.intervalDays, 3);
      expect(saved.createdAt.toUtc(), habit.createdAt.toUtc());

      await cleanup(tester);
    },
  );

  testWidgets('monthly-target habit round-trips on a name-only edit', (
    tester,
  ) async {
    final id = await repo.create(
      name: 'Concert',
      color: 0xFF2DD4A8,
      scheduleType: HabitScheduleType.monthlyTarget,
      targetPerMonth: 2,
    );
    final habit = (await repo.getById(id))!;

    await pumpEditor(tester, habit: habit);
    await scrollTo(tester, editorText('2× / month'));
    expect(editorText('2× / month'), findsOneWidget);

    await tester.enterText(
      find
          .descendant(of: editorForm(), matching: find.byType(M3ETextField))
          .first,
      'Concerts',
    );
    await tapSave(tester, 'Save');

    final saved = (await repo.getById(id))!;
    expect(saved.name, 'Concerts');
    expect(saved.scheduleType, HabitScheduleType.monthlyTarget);
    expect(saved.targetPerMonth, 2);
    expect(saved.intervalDays, isNull);

    await cleanup(tester);
  });

  testWidgets('interval below 2 blocks save until fixed', (tester) async {
    final id = await repo.create(
      name: 'Odd interval',
      color: 0xFF2DD4A8,
      scheduleType: HabitScheduleType.everyNDays,
      intervalDays: 1,
    );
    final habit = (await repo.getById(id))!;

    await pumpEditor(tester, habit: habit);

    await scrollTo(tester, editorText('Every day'));
    expect(
      editorText('Interval must be between 2 and 14 days.'),
      findsOneWidget,
    );
    expect(saveEnabled(tester, 'Save'), isFalse);

    await tester.tap(stepperIcon('Every day', M3EIcons.add));
    await tester.pump();
    expect(editorText('Every 2 days'), findsOneWidget);
    expect(editorText('Interval must be between 2 and 14 days.'), findsNothing);
    expect(saveEnabled(tester, 'Save'), isTrue);

    await cleanup(tester);
  });

  testWidgets('weekdays with none chosen blocks save until one is picked', (
    tester,
  ) async {
    await pumpEditor(tester);

    await tapText(tester, 'Weekdays');
    await scrollTo(tester, editorText('Pick at least one scheduled day.'));
    expect(editorText('Pick at least one scheduled day.'), findsOneWidget);
    expect(saveEnabled(tester, 'Add habit'), isFalse);

    await tester.tap(editorText('M'));
    await tester.pump();
    expect(editorText('Pick at least one scheduled day.'), findsNothing);
    expect(saveEnabled(tester, 'Add habit'), isTrue);

    await cleanup(tester);
  });

  testWidgets('quit habits hide schedule options', (tester) async {
    await pumpEditor(tester);

    await tapText(tester, 'Quit a habit');
    await tester.pump();

    expect(editorText('Schedule'), findsNothing);
    expect(editorText('Monthly target'), findsNothing);
    expect(editorText('Every N days'), findsNothing);
    expect(editorText('Quit date'), findsOneWidget);

    await cleanup(tester);
  });

  testWidgets('interval template round-trips through the editor', (
    tester,
  ) async {
    final template = kHabitTemplates.firstWhere((t) => t.id == 'vitamins');

    await pumpEditor(tester, template: template);
    await scrollTo(tester, editorText('Every 2 days'));
    expect(editorText('Every 2 days'), findsOneWidget);

    await tapSave(tester, 'Add habit');

    final habits = await repo.getAll();
    expect(habits, hasLength(1));
    expect(habits.single.scheduleType, HabitScheduleType.everyNDays);
    expect(habits.single.intervalDays, 2);

    await cleanup(tester);
  });

  testWidgets('template cards meet the 48dp minimum target height', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: SingleChildScrollView(child: TemplatePicker(onPick: (_) {})),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final card = find.byKey(const ValueKey('template-water'));
    expect(card, findsOneWidget);
    expect(tester.getSize(card).height, greaterThanOrEqualTo(48));

    await cleanup(tester);
  });

  testWidgets('at 360dp the schedule options stay reachable and a monthly '
      'selection round-trips on a name-only save', (tester) async {
    final id = await repo.create(
      name: 'Concert',
      color: 0xFF2DD4A8,
      scheduleType: HabitScheduleType.monthlyTarget,
      targetPerMonth: 2,
    );
    final habit = (await repo.getById(id))!;

    await pumpEditor(tester, habit: habit, width: 360, height: 800);

    // The Monthly / Every-N-days options are reachable at 360dp: they
    // render in the picker (visible, or behind its overflow menu — the
    // labels exist in the tree either way and nothing ellipsizes away).
    await scrollTo(tester, editorText('Schedule'));
    for (final label in ['Monthly target', 'Every N days']) {
      expect(editorText(label), findsWidgets, reason: label);
    }
    expect(tester.takeException(), isNull);

    // The stored monthly selection is shown (its stepper renders, which
    // only happens while Monthly target is the selected schedule).
    await scrollTo(tester, editorText('2× / month'));
    expect(editorText('2× / month'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Name-only save works at this width (back at the top, where the
    // name field lives).
    final scroller = await formScroller(tester);
    scroller.position.jumpTo(0);
    await tester.pump();
    await tester.enterText(
      find
          .descendant(of: editorForm(), matching: find.byType(M3ETextField))
          .first,
      'Concerts',
    );
    await tapSave(tester, 'Save');

    final saved = (await repo.getById(id))!;
    expect(saved.name, 'Concerts');
    expect(saved.scheduleType, HabitScheduleType.monthlyTarget);
    expect(saved.targetPerMonth, 2);
    expect(tester.takeException(), isNull);

    await cleanup(tester);
  });
}
