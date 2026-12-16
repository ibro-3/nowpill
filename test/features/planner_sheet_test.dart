import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/features/planner/planner_sheet.dart';
import 'package:nowpill/features/today/selected_day.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Pumps a launcher for the planner sheet and opens it.
Future<ProviderContainer> openPlanner(
  WidgetTester tester, {
  Size size = const Size(420, 900),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final db = createTestDatabase();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await db.close();
  });

  final container = ProviderContainer(
    overrides: [appDatabaseProvider.overrideWithValue(db)],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(textScale),
            ),
            child: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showPlannerSheet(context),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  expect(find.byType(PlannerSheet), findsOneWidget);
  return container;
}

void main() {
  testWidgets('month sheet lists the month and picks a day', (tester) async {
    final container = await openPlanner(tester);

    // Tap a day that is not today: picking today follows the clock instead
    // of pinning a date.
    final now = DateTime.now();
    final target = DateTime(now.year, now.month, now.day == 1 ? 2 : 1);
    await tester.tap(find.text('${target.day}').first);
    await tester.pumpAndSettle();

    expect(find.byType(PlannerSheet), findsNothing);
    expect(container.read(selectedDayProvider), target);
    expect(container.read(isViewingTodayProvider), isFalse);
  });

  testWidgets('renders at 320dp with 2x text without overflow', (tester) async {
    await openPlanner(tester, size: const Size(320, 700), textScale: 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('month paging buttons move the grid', (tester) async {
    await openPlanner(tester);
    final titleFinder = find.textContaining(RegExp(r'^\S+ \d{4}$'));
    final before = tester.widget<Text>(titleFinder.first).data!;
    await tester.tap(find.byIcon(M3EIcons.chevron_right));
    await tester.pumpAndSettle();
    expect(find.text(before), findsNothing);
    expect(find.byType(PlannerSheet), findsOneWidget);
  });

  testWidgets('picking today keeps the dashboard on today', (tester) async {
    final container = await openPlanner(tester);

    final today = DateTime.now();
    await tester.tap(find.text('${today.day}').first);
    await tester.pumpAndSettle();

    expect(find.byType(PlannerSheet), findsNothing);
    expect(container.read(selectedDayProvider), isNull);
    expect(container.read(isViewingTodayProvider), isTrue);
  });
}
