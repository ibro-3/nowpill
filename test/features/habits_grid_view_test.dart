import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/features/habits/habits_screen.dart';
import 'package:nowpill/features/habits/widgets/habit_grid_row.dart';
import 'package:nowpill/features/habits/widgets/year_heatmap.dart';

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

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const HabitsScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  }

  testWidgets('defaults to list mode without a year heatmap', (tester) async {
    final repo = HabitRepository(db);
    await repo.create(name: 'Meditate', color: 0xFF2DD4A8);

    await pumpScreen(tester);
    expect(find.text('Meditate'), findsOneWidget);
    expect(find.byType(YearHeatmap), findsNothing);
    expect(find.byType(HabitGridRow), findsNothing);
    await cleanup(tester);
  });

  testWidgets('grid mode shows year heatmap and score per habit', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    final id = await repo.create(name: 'Meditate', color: 0xFF2DD4A8);
    await repo.checkIn(id, formatDate(DateTime.now()));

    await pumpScreen(tester);
    await tester.tap(find.text('Grid').first);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(HabitGridRow), findsOneWidget);
    expect(find.byType(YearHeatmap), findsOneWidget);
    // One check-in today: score = 100 * 0.22 = 22.
    expect(find.bySemanticsLabel('Habit score 22 out of 100'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('grid mode lays out at 2x text scale without overflow', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    await repo.create(
      name: 'A very long habit name for wrapping',
      color: 0xFF2DD4A8,
    );

    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: M3ETheme(
            data: M3EThemeData.light(),
            child: const HabitsScreen(),
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.takeException(),
      isNull,
      reason: 'list mode at 2x text scale',
    );
    await tester.tap(find.text('Grid').first);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(HabitGridRow), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'grid mode at 2x');
    await cleanup(tester);
  });
}
