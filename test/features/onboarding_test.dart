import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/features/habits/templates.dart';
import 'package:nowpill/l10n/generated/app_localizations_en.dart';
import 'package:nowpill/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';

/// First-run gate: fresh installs see the intro, starters can be seeded, the
/// "what do you want more of?" step can seed a template pack, and dismissing
/// it (or skipping) lands on Today exactly once.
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

  Future<void> bootApp(WidgetTester tester, AppDatabase db) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const NowPillApp(),
      ),
    );
    await boot(tester);
  }

  test('intent choices map to the calm, movement and evening packs', () {
    final packs = templatePacks(AppLocalizationsEn());

    expect(
      packForIntent(packs, StarterIntent.calm).id,
      TemplatePackId.morningCalm,
    );
    expect(
      packForIntent(packs, StarterIntent.energy).id,
      TemplatePackId.movement,
    );
    expect(
      packForIntent(packs, StarterIntent.focus).id,
      TemplatePackId.eveningWindDown,
    );
  });

  testWidgets('fresh install seeds selected starter habits and enters Today', (
    tester,
  ) async {
    final db = createTestDatabase();
    await bootApp(tester, db);

    expect(find.text('Make today count'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);
    expect(find.text('Start with a few habits'), findsOneWidget);

    // Water and Read start selected; add Move too.
    await tester.tap(find.byKey(const ValueKey('starter-move')));
    await boot(tester);

    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);
    // Intent step: leave it unanswered.
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);

    expect(find.text('Today'), findsWidgets);
    final habits = await db.select(db.habits).get();
    expect(habits, hasLength(3));

    await cleanup(tester, db);
  });

  testWidgets('choosing Calm seeds the Morning calm pack', (tester) async {
    final db = createTestDatabase();
    await bootApp(tester, db);

    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);

    expect(find.text('What do you want more of?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('intent-calm')));
    await boot(tester);

    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);

    expect(find.text('Today'), findsWidgets);
    final names = (await db.select(db.habits).get())
        .map((habit) => habit.name)
        .toList();
    final calm = packForIntent(
      templatePacks(AppLocalizationsEn()),
      StarterIntent.calm,
    );
    for (final habit in calm.habits) {
      expect(names, contains(habit.name));
    }
    // The pack's "Drink water" replaces the starter of the same name instead
    // of creating a duplicate.
    expect(names.where((name) => name == 'Drink water'), hasLength(1));

    await cleanup(tester, db);
  });

  testWidgets('skipping the intent step keeps the starter habits', (
    tester,
  ) async {
    final db = createTestDatabase();
    await bootApp(tester, db);

    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);
    // Selecting a pack and then skipping the question must not seed it.
    await tester.tap(find.byKey(const ValueKey('intent-calm')));
    await boot(tester);
    await tester.tap(find.byKey(const ValueKey('onboarding-skip')));
    await boot(tester);

    // Skip only skips the question; the final step still starts tracking.
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);

    expect(find.text('Today'), findsWidgets);
    final names = (await db.select(db.habits).get())
        .map((habit) => habit.name)
        .toSet();
    expect(names, {'Drink water', 'Read a few pages'});
    expect(await db.select(db.routines).get(), isEmpty);

    await cleanup(tester, db);
  });

  testWidgets('onboarding scrolls instead of overflowing at 2x text', (
    tester,
  ) async {
    final db = createTestDatabase();
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1.0);
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await bootApp(tester, db);
    await tester.ensureVisible(find.byKey(const ValueKey('onboarding-next')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);

    await tester.ensureVisible(find.byKey(const ValueKey('starter-move')));
    await tester.pump();
    expect(find.byKey(const ValueKey('starter-move')), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'overflow on onboarding');

    await tester.ensureVisible(find.byKey(const ValueKey('onboarding-next')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await boot(tester);

    // The intent step adds the soul illustration and three choice cards.
    await tester.ensureVisible(find.byKey(const ValueKey('intent-focus')));
    await tester.pump();
    expect(find.byKey(const ValueKey('intent-focus')), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'overflow on intent step');
    await cleanup(tester, db);
  });

  testWidgets('skip enters Today without seeding anything', (tester) async {
    final db = createTestDatabase();
    await bootApp(tester, db);

    await tester.tap(find.byKey(const ValueKey('onboarding-skip')));
    await boot(tester);

    expect(find.text('Today'), findsWidgets);
    expect(await db.select(db.habits).get(), isEmpty);

    await cleanup(tester, db);
  });
}
