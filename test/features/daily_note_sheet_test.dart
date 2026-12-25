import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/features/journal/daily_note_sheet.dart';

import '../helpers/test_localizations.dart';

/// The daily-note sheet saves through Drift, and Drift streams keep the
/// fake-async test zone from finishing: unmount, pump, then close the
/// database inside the body (the same cleanup the chat screen tests use).
void main() {
  testWidgets('saves a mood and note on a day with no check-ins', (
    tester,
  ) async {
    final db = AppDatabase.withExecutor(
      NativeDatabase.memory(),
      deviceId: 'devA',
    );
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: M3ETheme(
            data: M3EThemeData.light(),
            child: const Scaffold(body: DailyNoteSheet(date: '2026-12-24')),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byIcon(M3EIcons.sentiment_very_satisfied));
    await tester.enterText(find.byType(M3ETextField).first, 'Good walk');
    await tester.tap(find.text('Save'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (await db.dailyNotesDao.forDate('2026-12-24') != null) break;
    }

    final saved = await db.dailyNotesDao.forDate('2026-12-24');
    expect(saved?.mood, 5);
    expect(saved?.note, 'Good walk');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  });
}
