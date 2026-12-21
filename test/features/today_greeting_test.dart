import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/features/today/today_screen.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// The Today greeting is chosen from the clock hour; these tests inject the
/// clock through [TodayScreen.clock] instead of waiting for the real time of
/// day.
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

  Future<void> pumpAt(WidgetTester tester, DateTime now) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(TodayScreen(clock: () => now)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  }

  testWidgets('greeting switches with the injected clock hour', (tester) async {
    await pumpAt(tester, DateTime(2026, 6, 1, 9));
    expect(find.text('Good morning'), findsOneWidget);

    await pumpAt(tester, DateTime(2026, 6, 1, 14));
    expect(find.text('Good afternoon'), findsOneWidget);
    expect(find.text('Good morning'), findsNothing);

    await pumpAt(tester, DateTime(2026, 6, 1, 19));
    expect(find.text('Good evening'), findsOneWidget);
    expect(find.text('Good afternoon'), findsNothing);

    await cleanup(tester);
  });

  testWidgets('greeting keeps the late-night and winding-down hours', (
    tester,
  ) async {
    await pumpAt(tester, DateTime(2026, 6, 1, 3));
    expect(find.text('Up late'), findsOneWidget);

    await pumpAt(tester, DateTime(2026, 6, 1, 23));
    expect(find.text('Winding down'), findsOneWidget);

    await cleanup(tester);
  });

  testWidgets('the greeting is an emphasized headline', (tester) async {
    await pumpAt(tester, DateTime(2026, 6, 1, 9));
    final theme = M3ETheme.of(tester.element(find.byType(TodayScreen)));
    final greeting = tester.widget<Text>(find.text('Good morning'));
    expect(
      greeting.style!.fontSize,
      theme.typography.emphasized.headlineSmall.fontSize,
    );
    await cleanup(tester);
  });
}
