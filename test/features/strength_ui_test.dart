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
import 'package:nowpill/domain/habit_schedule.dart';
import 'package:nowpill/domain/habit_strength_engine.dart';
import 'package:nowpill/domain/insights_engine.dart';
import 'package:nowpill/features/habits/habit_detail_screen.dart';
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

    // Expected semantics, replicated from the domain layer.
    final result = computeHabitStrength(
      schedule: const HabitSchedule.daily(),
      checkins: keys,
      today: now,
      startDate: createdAt.toLocal(),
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
}
