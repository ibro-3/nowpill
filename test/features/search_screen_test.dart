import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/chat_repository.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/features/search/search_screen.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Search screen: live grouped results over habits and notes,
/// accent-insensitive matching, and the empty/no-result states.
void main() {
  late AppDatabase db;

  setUp(() {
    db = createTestDatabase();
  });

  Widget wrap() {
    return ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(data: M3EThemeData.light(), child: const SearchScreen()),
      ),
    );
  }

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> type(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(EditableText).first, query);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  }

  testWidgets('empty query shows the hint, not results', (tester) async {
    await HabitRepository(db).create(name: 'Buy groceries', color: 1);
    await pumpScreen(tester);
    expect(find.textContaining('Find anything'), findsOneWidget);
    expect(find.text('Buy groceries'), findsNothing);
    await cleanup(tester);
  });

  testWidgets('finds habits grouped', (tester) async {
    await HabitRepository(db).create(name: 'Grocery run', color: 1);
    await ChatRepository(db).create('Remember the groceries');
    await pumpScreen(tester);
    await type(tester, 'grocer');

    expect(find.text('Habits'), findsOneWidget);
    expect(find.text('Notes'), findsOneWidget);
    expect(find.text('Grocery run'), findsOneWidget);
    expect(find.text('Remember the groceries'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('finds personal chat notes grouped with other results', (
    tester,
  ) async {
    await ChatRepository(db).create('Remember the groceries');
    await pumpScreen(tester);
    await type(tester, 'grocer');

    expect(find.text('Notes'), findsOneWidget);
    expect(find.text('Remember the groceries'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('finds journal notes grouped', (tester) async {
    await db.dailyNotesDao.upsert(
      date: '2026-12-24',
      mood: 4,
      note: 'Quiet groceries run, felt calm',
    );
    await pumpScreen(tester);
    await type(tester, 'grocer');

    expect(find.text('Journal'), findsOneWidget);
    expect(find.textContaining('Quiet groceries run'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('accent-insensitive matching', (tester) async {
    await HabitRepository(db).create(name: 'Llamar mañana', color: 1);
    await pumpScreen(tester);
    await type(tester, 'manana');
    expect(find.text('Llamar mañana'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('no results state', (tester) async {
    await HabitRepository(db).create(name: 'Buy groceries', color: 1);
    await pumpScreen(tester);
    await type(tester, 'zzzznotfound');
    expect(find.byKey(const ValueKey('search-no-results')), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('note results show a two-line preview', (tester) async {
    await ChatRepository(
      db,
    ).create('first line of the note\nsecond line with groceries to remember');
    await pumpScreen(tester);
    await type(tester, 'grocer');

    final text = tester.widget<Text>(find.textContaining('first line'));
    expect(text.maxLines, 2);
    expect(text.overflow, TextOverflow.ellipsis);
    // Still finds the note when the match is on the second line.
    expect(find.textContaining('first line'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('two-line note preview does not clip at 2x text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1.0);

    await ChatRepository(
      db,
    ).create('a fairly long note about groceries\nspanning a second line too');
    await pumpScreen(tester);
    await type(tester, 'grocer');

    // No RenderFlex overflow is thrown at large text sizes.
    expect(find.textContaining('fairly long note'), findsOneWidget);
    await cleanup(tester);
  });
}
