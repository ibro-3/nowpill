import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/features/planner/planner_screen.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

void main() {
  Future<void> boot(WidgetTester tester, {required Size size}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = createTestDatabase();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await db.close();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: PlannerScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  test('week navigation moves by whole Monday-start weeks', () {
    final monday = startOfWeek(DateTime(2026, 11, 28));
    expect(monday.weekday, DateTime.monday);
    final next = shiftPlannerWeek(monday, 1);
    final previous = shiftPlannerWeek(monday, -1);
    expect(next.difference(monday).inDays, 7);
    expect(previous.difference(monday).inDays, -7);
    expect(next.weekday, DateTime.monday);
  });

  testWidgets('shows an empty week on a compact phone', (tester) async {
    await boot(tester, size: const Size(390, 844));
    expect(find.textContaining('Week of'), findsOneWidget);
    expect(find.text('Nothing planned'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
  testWidgets('planner exposes a back action', (tester) async {
    await boot(tester, size: const Size(390, 844));
    expect(find.bySemanticsLabel('Back'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
