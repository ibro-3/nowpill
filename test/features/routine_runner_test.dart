import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/features/runner/routine_runner_screen.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = createTestDatabase();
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

  Widget wrapScaled(Widget child, double textScale) {
    return ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: M3ETheme(data: M3EThemeData.light(), child: child),
        ),
      ),
    );
  }

  Future<void> pumpRunner(WidgetTester tester, int routineId) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(RoutineRunnerScreen(routineId: routineId)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  }

  testWidgets('Done advances a step and writes the check-in; Skip finishes', (
    tester,
  ) async {
    final habits = HabitRepository(db);
    final routineId = await habits.createRoutine('Morning', 0xFF2DD4A8);
    final meditate = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    final read = await habits.create(name: 'Read', color: 0xFF5B8DEF);
    await habits.setHabitRoutine(meditate, routineId);
    await habits.setHabitRoutine(read, routineId);

    await pumpRunner(tester, routineId);
    expect(find.text('Meditate'), findsOneWidget);
    expect(find.text('1 of 2'), findsOneWidget);

    await tester.tap(find.text('Done').first);
    await settle(tester);
    expect(find.text('Read'), findsOneWidget);
    expect(find.text('2 of 2'), findsOneWidget);
    expect(
      (await habits.getCheckins(meditate)).map((c) => c.date),
      contains(formatDate(DateTime.now())),
    );

    await tester.tap(find.text('Skip for now').first);
    await settle(tester);
    expect(find.text('Routine complete'), findsOneWidget);
    expect(await habits.getCheckins(read), isEmpty);
    await cleanup(tester);
  });

  testWidgets('fits a 320dp window at 2x text scale', (tester) async {
    final habits = HabitRepository(db);
    final routineId = await habits.createRoutine('Morning', 0xFF2DD4A8);
    final meditate = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    await habits.setHabitRoutine(meditate, routineId);

    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScaled(RoutineRunnerScreen(routineId: routineId), 2),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    expect(find.text('Meditate'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('empty routine shows the empty state', (tester) async {
    final habits = HabitRepository(db);
    final routineId = await habits.createRoutine('Evening', 0xFF5B8DEF);

    await pumpRunner(tester, routineId);

    expect(find.text('Nothing left in this routine'), findsOneWidget);
    await cleanup(tester);
  });
}
