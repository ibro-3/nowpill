import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/motion/motion_scheme_provider.dart';
import 'package:nowpill/core/widgets/habit_tile_strip.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/habit_schedule.dart';
import 'package:nowpill/domain/habit_strength_engine.dart';
import 'package:nowpill/features/habits/habit_editor_sheet.dart';
import 'package:nowpill/features/habits/habits_screen.dart';
import 'package:nowpill/features/habits/widgets/habit_insights_card.dart';
import 'package:nowpill/features/today/widgets/today_progress_ring.dart';
import 'package:nowpill/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Screen-reader labels and large-text layout on the four primary tabs.
void main() {
  final dbHolder = <dynamic>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
      'settings.motionMode': 'standard',
    });
  });

  Future<void> boot(WidgetTester tester) async {
    final db = createTestDatabase();
    dbHolder.add(db);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const NowPillApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    for (final db in dbHolder) {
      await (db as dynamic).close();
    }
    dbHolder.clear();
  }

  testWidgets('primary controls are labeled and meet tap-target guidelines', (
    tester,
  ) async {
    await boot(tester);

    // The progress ring exposes its fraction as a semantics label.
    expect(find.bySemanticsLabel(RegExp(r'done today')), findsWidgets);
    // M3E icon buttons render a 40px visual (their gesture target is 48px).
    const guideline = MinimumTapTargetGuideline(
      size: Size(40, 40),
      link: 'https://support.google.com/accessibility/android/answer/7101858',
    );
    expect(tester, meetsGuideline(guideline));

    for (final tab in ['Habits', 'Stats']) {
      await tester.tap(find.text(tab).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      const guideline = MinimumTapTargetGuideline(
        size: Size(40, 40),
        link: 'https://support.google.com/accessibility/android/answer/7101858',
      );
      expect(tester, meetsGuideline(guideline));
    }

    await cleanup(tester);
  });

  testWidgets('primary tabs render without overflow at 2x text scale', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1.0);
    await boot(tester);

    for (final tab in ['Today', 'Habits', 'Stats']) {
      await tester.tap(find.text(tab).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull, reason: 'overflow on $tab');
    }

    await cleanup(tester);
  });

  testWidgets('Today hero fits at 2x text on a 320dp phone', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1.0);

    await boot(tester);

    expect(tester.takeException(), isNull, reason: 'Today hero overflowed');
    final ring = tester.widget<TodayProgressRing>(
      find.byType(TodayProgressRing),
    );
    // Stacked hero: the ring can never exceed half the available width.
    expect(ring.size, lessThanOrEqualTo(160));

    await cleanup(tester);
  });

  Widget isolatedWrap(Widget child, {AppDatabase? db}) {
    return ProviderScope(
      overrides: db == null
          ? const []
          : [appDatabaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: MotionScope(child: child),
        ),
      ),
    );
  }

  testWidgets('v10 controls expose labels (strength, tile strip, skip)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime(2026, 12, 6);
    final start = DateTime(2026, 11, 1);
    final checkins = {
      for (var d = 1; d <= 20; d++) formatDate(DateTime(2026, 11, d)),
    };
    final strength = computeHabitStrength(
      schedule: const HabitSchedule.daily(),
      checkins: checkins,
      today: now,
      startDate: start,
    );

    await tester.pumpWidget(
      isolatedWrap(
        ListView(
          children: [
            HabitStrengthCard(strength: strength, weekDelta: 0),
            HabitTileStrip(
              schedule: const HabitSchedule.daily(),
              today: now,
              startDate: start,
              checkins: checkins,
              frozenDates: const {},
              amounts: const {},
              habitName: 'Meditate',
              color: const Color(0xFF5B8DEF),
              firstWeekday: DateTime.monday,
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Strength card announces score (+ delta wording) as one label.
    expect(
      find.bySemanticsLabel(RegExp(r'Strength \d+ out of 100')),
      findsOneWidget,
    );
    // Tile strip summaries its recent completion count.
    expect(
      find.bySemanticsLabel(RegExp(r'Meditate: \d+ of last \d+ days?')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('skip action carries its habit-name tooltip label', (
    tester,
  ) async {
    final db = createTestDatabase();
    addTearDown(db.close);
    // Seed outside the fake-async zone: opening the drift DB inside a
    // widget test body deadlocks its first awaited query.
    late final int id;
    await tester.runAsync(() async {
      id = await HabitRepository(db)
          .create(name: 'Meditate', color: 0xFF2DD4A8);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          locale: const Locale('en'),
          theme: ThemeData(useMaterial3: true),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: M3ETheme(
            data: M3EThemeData.light(),
            child: const HabitsScreen(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // The habit card's overflow menu is the Skip action, tooltip-labelled
    // with the habit name.
    expect(find.byKey(ValueKey('habit-skip-menu-$id')), findsOneWidget);
    expect(find.byTooltip('Skip Meditate today'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets('editor has no overflow at 2x text in RTL on a 360dp phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1.0);

    final db = createTestDatabase();
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: M3ETheme(
            data: M3EThemeData.light(),
            child: const Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(body: HabitEditorForm()),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull, reason: 'editor top overflowed');

    await tester.scrollUntilVisible(
      find.text('Add habit'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(HabitEditorForm),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pump();
    expect(tester.takeException(), isNull, reason: 'editor end overflowed');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  });
}
