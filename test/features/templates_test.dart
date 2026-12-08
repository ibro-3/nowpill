import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/features/habits/templates.dart';
import 'package:nowpill/features/habits/templates_sheet.dart';
import 'package:nowpill/l10n/generated/app_localizations_en.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = createTestDatabase();
  });

  tearDown(() async => db.close());

  test('applying the challenge pack sets a 28-day end date', () async {
    final repo = HabitRepository(db);
    final packs = templatePacks(AppLocalizationsEn());
    final challenge = packs.firstWhere((p) => p.challengeDays != null);

    final added = await applyTemplate(repo, challenge);

    expect(added, challenge.habits.length);
    final habits = await repo.getAll();
    expect(habits, hasLength(challenge.habits.length));
    final expectedEnd = formatDate(
      DateTime.now().add(Duration(days: challenge.challengeDays!)),
    );
    for (final habit in habits) {
      expect(habit.endDate, expectedEnd);
      expect(habit.routineId, isNotNull);
    }
    // Re-applying adds nothing (name guard).
    expect(await applyTemplate(repo, challenge), 0);
    expect(await repo.getAll(), hasLength(challenge.habits.length));
  });

  testWidgets('sheet lists packs and Add applies one', (tester) async {
    tester.view.physicalSize = const Size(420, 1400);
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
                    onPressed: () => showTemplatesSheet(context),
                    child: const Text('open templates'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open templates'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Morning calm'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('template-add-0')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const Key('template-add-0')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final habits = await HabitRepository(db).getAll();
    expect(
      habits.length,
      templatePacks(AppLocalizationsEn()).first.habits.length,
    );
    expect(
      habits.every((h) => h.scheduleType == HabitScheduleType.daily),
      isTrue,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
