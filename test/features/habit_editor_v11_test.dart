import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/features/habits/habit_editor_sheet.dart';
import 'package:nowpill/features/habits/habit_icons.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = createTestDatabase();
  });

  late SemanticsHandle semanticsHandle;

  Widget wrap(Widget child) {
    return ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
  }

  Future<void> cleanup(WidgetTester tester) async {
    semanticsHandle.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  }

  Future<void> pumpForm(WidgetTester tester, {Habit? habit}) async {
    semanticsHandle = tester.ensureSemantics();
    // Expanded width: all five schedule segments render (at phone width the
    // group correctly collapses the longest labels into its overflow menu).
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(HabitEditorForm(habit: habit)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('creating an every-3-days habit persists the interval', (
    tester,
  ) async {
    await pumpForm(tester);
    await tester.enterText(find.byType(M3ETextField).first, 'Vitamin D');
    await tester.ensureVisible(find.text('Every N days').first);
    await tester.tap(find.text('Every N days').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Every 2 days'), findsOneWidget);
    // Default interval is 2; increase once to 3.
    await tester.ensureVisible(find.bySemanticsLabel('Increase').first);
    await tester.tap(find.bySemanticsLabel('Increase').first);
    await tester.pump();
    await tester.ensureVisible(find.text('Add habit').first);
    await tester.tap(find.text('Add habit').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final habits = await HabitRepository(db).getAll();
    expect(habits, hasLength(1));
    expect(habits.single.scheduleType, HabitScheduleType.intervalDays);
    expect(habits.single.intervalDays, 3);
    await cleanup(tester);
  });

  testWidgets('health auto check-in metric persists with a numeric goal', (
    tester,
  ) async {
    await pumpForm(tester);
    await tester.enterText(find.byType(M3ETextField).first, 'Walk');
    await tester.enterText(find.byType(M3ETextField).at(2), '5000');
    await tester.ensureVisible(find.text('Steps').first);
    await tester.tap(find.text('Steps').first);
    await tester.pump();
    await tester.ensureVisible(find.text('Add habit').first);
    await tester.tap(find.text('Add habit').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final habits = await HabitRepository(db).getAll();
    expect(habits, hasLength(1));
    expect(habits.single.healthMetric, HealthMetric.steps);
    await cleanup(tester);
  });

  testWidgets('at-most goal mode persists with a numeric goal', (tester) async {
    await pumpForm(tester);
    await tester.enterText(find.byType(M3ETextField).first, 'Water');
    // Daily goal field is the third text field (after name and notes).
    await tester.enterText(find.byType(M3ETextField).at(2), '2');
    await tester.ensureVisible(find.text('At most').first);
    await tester.tap(find.text('At most').first);
    await tester.pump();
    await tester.ensureVisible(find.text('Add habit').first);
    await tester.tap(find.text('Add habit').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final habits = await HabitRepository(db).getAll();
    expect(habits, hasLength(1));
    expect(habits.single.goalMode, GoalMode.atMost);
    expect(habits.single.targetAmount, 2);
    await cleanup(tester);
  });

  testWidgets('timed goal needs a target amount', (tester) async {
    await pumpForm(tester);
    expect(find.byKey(const ValueKey('timed-goal')), findsNothing);

    await tester.enterText(find.byType(M3ETextField).at(2), '25');
    await tester.pump();
    expect(find.byKey(const ValueKey('timed-goal')), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('timed goal is hidden for weekly targets and quit habits', (
    tester,
  ) async {
    await pumpForm(tester);
    await tester.enterText(find.byType(M3ETextField).at(2), '25');
    await tester.pump();
    expect(find.byKey(const ValueKey('timed-goal')), findsOneWidget);

    await tester.ensureVisible(find.text('Weekly').first);
    await tester.tap(find.text('Weekly').first);
    await tester.pump();
    expect(find.byKey(const ValueKey('timed-goal')), findsNothing);

    await tester.ensureVisible(find.text('Quit a habit').first);
    await tester.tap(find.text('Quit a habit').first);
    await tester.pump();
    expect(find.byKey(const ValueKey('timed-goal')), findsNothing);
    await cleanup(tester);
  });

  testWidgets('the timed switch announces its label once', (tester) async {
    await pumpForm(tester);
    await tester.enterText(find.byType(M3ETextField).at(2), '25');
    await tester.pump();

    var root = tester.getSemantics(find.byKey(const ValueKey('timed-goal')));
    while (root.parent != null) {
      root = root.parent!;
    }
    final labels = <String>[];
    void visit(SemanticsNode node) {
      if (node.label.isNotEmpty) labels.add(node.label);
      node.visitChildren((child) {
        visit(child);
        return true;
      });
    }

    visit(root);
    expect(
      labels.expand((label) => 'Timed goal'.allMatches(label)),
      hasLength(1),
      reason: 'the visible label and the switch must not announce it twice',
    );
    final data = tester
        .getSemantics(find.byKey(const ValueKey('timed-goal')))
        .getSemanticsData();
    // One node owns both the label and the toggle state (off by default).
    expect(data.flagsCollection.isToggled, Tristate.isFalse);
    await cleanup(tester);
  });

  testWidgets('a timed goal hides at-most and saves atLeast', (tester) async {
    await pumpForm(tester);
    await tester.enterText(find.byType(M3ETextField).first, 'Focus');
    await tester.enterText(find.byType(M3ETextField).at(2), '25');
    await tester.pump();
    await tester.ensureVisible(find.text('At most').first);
    await tester.tap(find.text('At most').first);
    await tester.pump();
    expect(find.text('At most'), findsWidgets);

    await tester.ensureVisible(find.byKey(const ValueKey('timed-goal')));
    await tester.tap(find.byKey(const ValueKey('timed-goal')));
    await tester.pump();
    expect(
      find.text('At most'),
      findsNothing,
      reason: 'a timed goal is always at-least',
    );

    await tester.ensureVisible(find.text('Add habit').first);
    await tester.tap(find.text('Add habit').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final habits = await HabitRepository(db).getAll();
    expect(habits, hasLength(1));
    expect(habits.single.timed, isTrue);
    expect(habits.single.goalMode, GoalMode.atLeast);
    expect(habits.single.targetAmount, 25);
    await cleanup(tester);
  });

  testWidgets('clearing a quit date keeps the stored clean-day anchor', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    final oldAnchor = DateTime.now().subtract(const Duration(days: 40)).toUtc();
    final id = await repo.create(
      name: 'Smoking',
      color: 0xFF2DD4A8,
      kind: HabitKind.quit,
      createdAt: oldAnchor,
    );
    final before = (await repo.getById(id))!;

    await pumpForm(tester, habit: before);
    expect(find.text('Quit date'), findsOneWidget);

    await tester.ensureVisible(find.bySemanticsLabel('Clear quit date'));
    await tester.tap(find.bySemanticsLabel('Clear quit date'));
    await tester.pump();
    // The pending date is cleared, not replaced with today.
    expect(find.text('Set quit date'), findsOneWidget);

    await tester.ensureVisible(find.text('Save').first);
    await tester.tap(find.text('Save').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final after = (await repo.getById(id))!;
    expect(after.createdAt, before.createdAt);
    expect(
      after.createdAt.isBefore(
        DateTime.now().subtract(const Duration(days: 30)),
      ),
      isTrue,
      reason: 'saving must not reset the quit anchor to today',
    );
    await cleanup(tester);
  });

  testWidgets('the icon row opens a previewing picker', (tester) async {
    await pumpForm(tester);

    await tester.ensureVisible(find.text('Icon'));
    await tester.tap(find.text('Icon'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(M3EFullScreenDialog), findsOneWidget);
    Finder rows() => find.descendant(
      of: find.byType(M3EFullScreenDialog),
      matching: find.byType(M3EListItem),
    );
    expect(rows(), findsNWidgets(kHabitIcons.length));
    expect(find.byKey(const ValueKey('option-preview')), findsOneWidget);

    await tester.tap(rows().at(1), warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.widget<M3EListItem>(rows().at(1)).selected, isTrue);
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('the colour row opens a picker with all brand colours', (
    tester,
  ) async {
    await pumpForm(tester);

    await tester.ensureVisible(find.text('Color'));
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
    await cleanup(tester);
  });
}
