import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/features/habits/habit_editor_sheet.dart';
import 'package:nowpill/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';

/// First-run gate: fresh installs see the intro, starters can be seeded, and
/// dismissing it (or skipping) lands on Today exactly once.
void main() {
  Future<void> boot(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> cleanup(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  }

  testWidgets('fresh install seeds selected starter habits and enters Today', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final db = createTestDatabase();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const NowPillApp(),
      ),
    );
    await boot(tester);

    expect(find.text('Make today count'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);
    expect(find.text('Start with a few habits'), findsOneWidget);

    // Water and Read start selected; add Move too.
    await tester.tap(find.byKey(const ValueKey('starter-move')));
    await boot(tester);

    // The template catalogue makes step 1 scroll past the actions on short
    // screens, so bring Next into view before tapping (keys unchanged).
    await tester.ensureVisible(find.byKey(const ValueKey('onboarding-next')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('onboarding-next')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);

    expect(find.text('Today'), findsWidgets);
    final habits = await db.select(db.habits).get();
    expect(habits, hasLength(3));

    await cleanup(tester, db);
  });

  testWidgets('tapping an onboarding template pre-fills the editor', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final db = createTestDatabase();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const NowPillApp(),
      ),
    );
    await boot(tester);

    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);
    expect(find.text('Start with a few habits'), findsOneWidget);

    // Catalogue templates augment the three starter cards still above them.
    // Stretch sits at the top of the catalogue's internal scroll viewport.
    expect(find.byKey(const ValueKey('starter-water')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('template-stretch')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('template-stretch')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1200));

    // The editor opens pre-filled, but nothing exists in the database until
    // the user confirms there. (Confirm-to-create through the same editor
    // is covered by the template-picker test in share_card_test.)
    // Matches both the picker label behind the sheet and the editor's
    // pre-filled name field.
    expect(find.text('Stretch for five minutes'), findsWidgets);
    expect(
      await db.select(db.habits).get(),
      isEmpty,
      reason: 'tapping a template must not auto-create a habit',
    );

    // Dismissing the editor (cancel) still creates nothing.
    Navigator.of(tester.element(find.byType(HabitEditorForm))).pop();
    await boot(tester);
    expect(
      await db.select(db.habits).get(),
      isEmpty,
      reason: 'dismissing the pre-filled editor must not create a habit',
    );

    await cleanup(tester, db);
  });

  testWidgets('onboarding scrolls instead of overflowing at 2x text', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final db = createTestDatabase();
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1.0);
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const NowPillApp(),
      ),
    );
    await boot(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('onboarding-next')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);

    await tester.ensureVisible(find.byKey(const ValueKey('starter-move')));
    await tester.pump();
    expect(find.byKey(const ValueKey('starter-move')), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'overflow on onboarding');
    await cleanup(tester, db);
  });

  testWidgets('skip enters Today without seeding anything', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = createTestDatabase();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const NowPillApp(),
      ),
    );
    await boot(tester);

    await tester.tap(find.byKey(const ValueKey('onboarding-skip')));
    await boot(tester);

    expect(find.text('Today'), findsWidgets);
    expect(await db.select(db.habits).get(), isEmpty);

    await cleanup(tester, db);
  });
}
