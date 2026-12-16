import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/features/today/today_screen.dart';

import '../helpers/test_localizations.dart';

/// Counts SELECT statements so the Today path can be checked for N+1 query
/// growth: the same screen with more habits must not open more queries.
class _CountingInterceptor extends QueryInterceptor {
  int selects = 0;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    selects++;
    return super.runSelect(executor, statement, args);
  }
}

void main() {
  testWidgets('Today issues a constant number of queries as habits grow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Future<int> selectsFor(int habitCount) async {
      final interceptor = _CountingInterceptor();
      final db = AppDatabase.withExecutor(
        NativeDatabase.memory().interceptWith(interceptor),
      );
      final habits = HabitRepository(db);
      for (var i = 0; i < habitCount; i++) {
        await habits.create(name: 'Habit $i', color: 0xFF2DD4A8);
      }
      // Seeding is not the path under test.
      interceptor.selects = 0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: ThemeData(useMaterial3: true),
            localizationsDelegates: testLocalizationsDelegates,
            supportedLocales: testSupportedLocales,
            home: M3ETheme(
              data: M3EThemeData.light(),
              child: const TodayScreen(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final selects = interceptor.selects;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await db.close();
      return selects;
    }

    final few = await selectsFor(2);
    final many = await selectsFor(6);
    expect(few, greaterThan(0), reason: 'the setup issued no SELECTs at all');
    expect(
      many,
      few,
      reason:
          'Today ran $many SELECTs for 6 habits vs $few for 2: a per-habit '
          'query is growing with the habit count (N+1).',
    );
  });
}
