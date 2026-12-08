import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/features/stats/widgets/year_share_card.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

void main() {
  testWidgets('card renders the year figures', (tester) async {
    final year = DateTime.now().year;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(createTestDatabase()),
        ],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: M3ETheme(
            data: M3EThemeData.light(),
            child: YearShareCard(
              data: (
                year: year,
                checkins: 42,
                bestStreak: 21,
                habits: 5,
                activeDays: {
                  formatDate(DateTime(year, 1, 6)),
                  formatDate(DateTime(year, 1, 7)),
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('$year'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
    expect(find.text('21'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dialog previews the card with a Share action', (tester) async {
    final db = createTestDatabase();
    addTearDown(db.close);
    tester.view.physicalSize = const Size(500, 1200);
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
            child: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showYearShareDialog(context),
                    child: const Text('open share'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open share'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byType(YearShareCard), findsOneWidget);
    expect(find.text('Share year card'), findsWidgets);
    // Pop the dialog first: tearing down with its route (and spring
    // controllers) still mounted never completes under fake async.
    await tester.tap(find.text('Cancel'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(YearShareCard), findsNothing);
    // Flush any delayed timers the dialog machinery scheduled, then tear
    // down like the other dialog tests (shrink → pump → db.close).
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
  });
}
