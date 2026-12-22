import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/features/habits/habit_editor_sheet.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// The stacking picker only offers active habits other than the edited one.
/// A stored trigger that is no longer offered displays as None, and saving
/// that displayed None must clear the link (not silently keep the hidden uuid).
void main() {
  late AppDatabase db;
  late HabitRepository habits;

  setUp(() {
    db = createTestDatabase();
    habits = HabitRepository(db);
  });

  tearDown(() async => db.close());

  Widget wrap(Widget child) {
    return ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
  }

  Future<void> pumpForm(WidgetTester tester, {Habit? habit}) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(HabitEditorForm(habit: habit)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('an ineligible stored stacking trigger is cleared on save', (
    tester,
  ) async {
    final triggerId = await habits.create(name: 'Meditate', color: 1);
    final targetId = await habits.create(name: 'Journal', color: 1);
    final trigger = (await habits.getById(triggerId))!;
    await habits.setStackedAfter(targetId, trigger.uuid);
    // An archived trigger is no longer offered by the stacking picker, so
    // the editor displays None for the stored link.
    await habits.archive(triggerId);
    final stored = (await habits.getById(targetId))!;
    expect(stored.stackedAfterUuid, trigger.uuid);

    await pumpForm(tester, habit: stored);
    await tester.ensureVisible(find.text('Stack after'));
    await tester.pump();
    expect(find.text('No stack'), findsWidgets);

    await tester.ensureVisible(find.text('Save'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final saved = (await habits.getById(targetId))!;
    expect(
      saved.stackedAfterUuid,
      isNull,
      reason: 'displayed None must persist as a cleared link',
    );

    // Unmount before the database closes so drift's stream store can drain.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  });
}
