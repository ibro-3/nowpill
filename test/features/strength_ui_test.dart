import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/motion/motion_scheme_provider.dart';
import 'package:nowpill/core/widgets/floating_score_label.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/habit_schedule.dart';
import 'package:nowpill/domain/habit_strength_engine.dart';
import 'package:nowpill/domain/insights_engine.dart';
import 'package:nowpill/features/habits/habit_detail_screen.dart';
import 'package:nowpill/features/habits/habit_providers.dart';
import 'package:nowpill/features/habits/widgets/habit_insights_card.dart';
import 'package:nowpill/features/today/today_screen.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Task 6: habit-strength card on the detail screen and the floating
/// score label on check-in (Today + Habits).
void main() {
  late AppDatabase db;
  late HabitRepository habits;

  setUp(() {
    db = createTestDatabase();
    habits = HabitRepository(db);
  });

  Widget wrap(Widget child, {bool osReduced = false}) {
    return ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: osReduced),
          child: M3ETheme(
            data: M3EThemeData.light(),
            child: MotionScope(child: child),
          ),
        ),
      ),
    );
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  }

  testWidgets(
    'check-in shows floating label that rises and fades, then removes itself',
    (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
      await tester.pumpWidget(wrap(const TodayScreen()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.bySemanticsLabel('Check in Meditate'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      // Mid-animation: the +1 label is visible above the pill.
      expect(find.byType(FloatingScoreLabel), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);
      final startDy = tester.getTopLeft(find.text('+1')).dy;

      // It travels upward (rises)…
      await tester.pump(const Duration(milliseconds: 150));
      final risenDy = tester.getTopLeft(find.text('+1')).dy;
      expect(risenDy, lessThan(startDy));

      // …then settles, fades, and removes itself.
      await tester.pump(const Duration(milliseconds: 2500));
      await tester.pump();
      expect(find.byType(FloatingScoreLabel), findsNothing);
      expect(find.text('+1'), findsNothing);
      expect(tester.takeException(), isNull);
      await cleanup(tester);
    },
  );

  testWidgets('reduced motion: check-in shows no travelling label', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    await tester.pumpWidget(wrap(const TodayScreen(), osReduced: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.bySemanticsLabel('Check in Meditate'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(FloatingScoreLabel), findsNothing);
    expect(find.text('+1'), findsNothing);
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('detail strength card announces score and week delta to '
      'semantics', (tester) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    final createdAt = DateTime(now.year, now.month, now.day - 29).toUtc();
    final id = await habits.create(
      name: 'Meditate',
      color: 0xFF2DD4A8,
      createdAt: createdAt,
    );
    // Perfect for 27 days, then three missed days (today included): the
    // score is high but falling this week.
    final keys = <String>{};
    for (var offset = 29; offset >= 3; offset--) {
      final day = DateTime(now.year, now.month, now.day - offset);
      keys.add(formatDate(day));
      await habits.checkIn(id, formatDate(day));
    }

    // Expected semantics, replicated from the domain layer. 27 perfect days
    // earn freeze tokens (wallet caps at 3), so the streak replay bridges
    // the misses at -2 and -1 in auto mode (today is never bridged): the
    // provider feeds those replayed dates in as frozen observations.
    final bridged = <String>{
      formatDate(DateTime(now.year, now.month, now.day - 2)),
      formatDate(DateTime(now.year, now.month, now.day - 1)),
    };
    final result = computeHabitStrength(
      schedule: const HabitSchedule.daily(),
      checkins: keys,
      today: now,
      startDate: createdAt.toLocal(),
      frozenDates: bridged,
    );
    final delta = strengthWeekDelta(result.series, now)!.round();
    final score = result.current.round();
    expect(delta, lessThan(0), reason: 'seeded history must decline');
    final expected = delta < 0
        ? 'Strength $score out of 100, down ${-delta} this week'
        : 'Strength $score out of 100, up $delta this week';

    await tester.pumpWidget(wrap(HabitDetailScreen(habitId: id)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(HabitStrengthCard), findsOneWidget);
    expect(find.byType(LineChart), findsOneWidget);
    expect(find.bySemanticsLabel(expected), findsOneWidget);
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets(
    'auto-mode token-bridged miss feeds the frozen observation into strength',
    (tester) async {
      tester.view.physicalSize = const Size(420, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final yesterday = today.subtract(const Duration(days: 1));
      // Auto freeze mode (default): no persisted freeze rows are ever
      // created — the replay bridges the miss with the earned token.
      final id = await habits.create(
        name: 'Stretch',
        color: 0xFFEF5DA8,
        freezeMode: FreezeMode.auto,
        createdAt: today.subtract(const Duration(days: 8)).toUtc(),
      );
      // Days -8..-2 checked (7-day streak earns 1 token), yesterday missed,
      // today checked.
      for (var offset = 8; offset >= 2; offset--) {
        final day = DateTime(now.year, now.month, now.day - offset);
        await habits.checkIn(id, formatDate(day));
      }
      await habits.checkIn(id, formatDate(today));

      await tester.pumpWidget(wrap(HabitDetailScreen(habitId: id)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Preconditions: auto mode left no persisted freeze row, yet the
      // streak replay bridged yesterday with the earned token.
      expect(await habits.getFreezes(id), isEmpty);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HabitDetailScreen)),
      );
      expect(
        container.read(habitStreakProvider(id)).frozenDates,
        contains(formatDate(yesterday)),
      );

      // Hand-derived EMA (alpha 0.08/day, score = 100*s):
      // 7 perfect days:    s = 1 - 0.92^7 = 0.4421533988 -> 44.2153
      // frozen yesterday:  s += 0.08*(0.5 - s)           -> 44.6781
      // today perfect:     s += 0.08*(1.0 - s)           -> 49.1039
      // (Counting yesterday as a plain 0.0 miss instead would end at
      // 45.4239, so this pins the frozen observation, not just decay.)
      final strength = container.read(habitStrengthProvider(id));
      final frozenEntry = strength.series.singleWhere(
        (e) => formatDate(e.day) == formatDate(yesterday),
      );
      expect(frozenEntry.score, closeTo(44.67811268624384, 1e-6));
      expect(strength.current, closeTo(49.103863671344335, 1e-6));
      expect(tester.takeException(), isNull);
      await cleanup(tester);
    },
  );
}
