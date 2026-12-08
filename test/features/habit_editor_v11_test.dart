import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/features/habits/habit_editor_sheet.dart';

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

  Future<void> pumpForm(WidgetTester tester) async {
    semanticsHandle = tester.ensureSemantics();
    // Expanded width: all five schedule segments render (at phone width the
    // group correctly collapses the longest labels into its overflow menu).
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const HabitEditorForm()));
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
}
