import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/widgets/soul_illustration.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/features/stats/stats_screen.dart';
import 'package:nowpill/features/stats/widgets/mood_card.dart';
import 'package:nowpill/features/stats/widgets/streak_leaderboard.dart';
import 'package:nowpill/features/stats/widgets/trend_chart.dart';
import 'package:nowpill/features/stats/widgets/weekday_breakdown_card.dart';
import 'package:nowpill/features/stats/widgets/weekly_bars.dart';
import 'package:nowpill/features/stats/widgets/weekly_review_card.dart';
import 'package:nowpill/features/stats/widgets/year_activity_heatmap.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = createTestDatabase();
  });

  Widget wrap(Widget child) {
    return ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(data: M3EThemeData.light(), child: child),
      ),
    );
  }

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const StatsScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // Let the staggered spring entrances run.
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    // Flush any stagger timer a just-built entrance scheduled (max 180ms)
    // before the test binding checks for pending timers.
    await tester.pump(const Duration(milliseconds: 200));
    await db.close();
  }

  /// Backdates a habit's creation so check-ins from earlier days count toward
  /// its streak (check-ins before the creation day are legitimately excluded).
  Future<void> backdateHabit(int id, DateTime createdAt) async {
    final habit = await HabitRepository(db).getById(id);
    await HabitRepository(db)
        .update(habit!.copyWith(createdAt: createdAt.toUtc()));
  }

  testWidgets('empty state shows when there is no data', (tester) async {
    await pumpScreen(tester);
    expect(find.byType(SoulIllustration), findsOneWidget);
    expect(find.byType(TrendChart), findsNothing);
    await cleanup(tester);
  });

  testWidgets('seeded data renders all sections', (tester) async {
    final habits = HabitRepository(db);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    // A habit with a 3-day streak (today + previous two days).
    final habitId = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    await backdateHabit(habitId, today.subtract(const Duration(days: 10)));
    for (var i = 0; i < 3; i++) {
      await habits.checkIn(
        habitId,
        formatDate(today.subtract(Duration(days: i))),
      );
    }
    await habits.create(name: 'Read', color: 0xFF5B8DEF);

    await pumpScreen(tester);

    expect(find.text('Last 30 days'), findsOneWidget);
    expect(find.text('Weekly summary'), findsOneWidget);
    expect(find.byType(TrendChart), findsOneWidget);
    expect(find.byType(WeeklyBars), findsOneWidget);
    expect(find.byType(SoulIllustration), findsNothing);

    // Summary tiles: 3 check-ins, best streak 3.
    expect(find.text('check-ins'), findsOneWidget);
    expect(find.text('best streak'), findsOneWidget);

    // Supporting pane: the leaderboard sits just below the fold on this
    // viewport; the review and completion cards need a scroll.
    expect(find.text('Streak leaderboard'), findsOneWidget);
    expect(find.byType(StreakLeaderboard), findsOneWidget);
    expect(find.text('best 3d'), findsOneWidget);

    // Regression: every entrance card must actually become visible (the
    // stagger once left the last card stuck at opacity 0). Check the Opacity
    // inside each keyed entrance, not M3E-internal ones.
    void expectEntranceVisible(int i) {
      final opacity = tester.widget<Opacity>(
        find
            .descendant(
              of: find.byKey(ValueKey('stats-entrance-$i')),
              matching: find.byType(Opacity),
            )
            .first,
      );
      expect(
        opacity.opacity,
        greaterThan(0.99),
        reason: 'entrance $i should be fully visible',
      );
    }

    for (var i = 0; i < 3; i++) {
      expectEntranceVisible(i);
    }

    await tester.scrollUntilVisible(find.byType(WeeklyReviewCard), 300);
    await tester.pump(const Duration(milliseconds: 400));
    expectEntranceVisible(3);

    expect(find.text('Weekly review'), findsOneWidget);
    expect(find.byType(WeeklyReviewCard), findsOneWidget);

    // Leaderboard + habit-completion list both name each habit.
    expect(find.text('Meditate'), findsWidgets);
    expect(find.text('Read'), findsWidgets);
    await cleanup(tester);
  });

  testWidgets('leaderboard ranks by current streak', (tester) async {
    final habits = HabitRepository(db);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final gym = await habits.create(name: 'Gym', color: 0xFFFF6B5E);
    final read = await habits.create(name: 'Read', color: 0xFF5B8DEF);
    await backdateHabit(gym, today.subtract(const Duration(days: 10)));
    await backdateHabit(read, today.subtract(const Duration(days: 10)));
    // Read: 5-day streak; Gym: 1-day streak.
    for (var i = 0; i < 5; i++) {
      await habits.checkIn(read, formatDate(today.subtract(Duration(days: i))));
    }
    await habits.checkIn(gym, formatDate(today));

    await pumpScreen(tester);

    final rows = tester
        .widgetList<StreakLeaderboard>(find.byType(StreakLeaderboard))
        .single
        .entries;
    expect(rows.first.name, 'Read');
    expect(rows.first.currentStreak, 5);
    expect(rows[1].name, 'Gym');
    expect(rows[1].currentStreak, 1);
    await cleanup(tester);
  });

  testWidgets('weekly-target habit shows week units on leaderboard', (
    tester,
  ) async {
    final habits = HabitRepository(db);
    await habits.create(
      name: 'Journal',
      color: 0xFF9B6DFF,
      scheduleType: HabitScheduleType.weeklyTarget,
      targetPerWeek: 3,
    );

    await pumpScreen(tester);
    expect(
      find.descendant(
        of: find.byType(StreakLeaderboard),
        matching: find.text('Journal'),
      ),
      findsOneWidget,
    );
    // Weekly habits render "wk" units, not "d".
    expect(find.text('wk'), findsWidgets);
    await cleanup(tester);
  });

  testWidgets('range toggle changes the trend window', (tester) async {
    final habits = HabitRepository(db);
    final id = await habits.create(name: 'Walk', color: 0xFF4CB944);
    await habits.checkIn(id, formatDate(DateTime.now()));

    await pumpScreen(tester);
    expect(find.text('Last 30 days'), findsOneWidget);

    // Connected button groups build an offstage measurement copy of each
    // label; the first copy is the visible, tappable one.
    await tester.tap(find.text('90 days').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Last 90 days'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('completion and routine cards rank active habits', (
    tester,
  ) async {
    final habits = HabitRepository(db);
    final routineId = await habits.createRoutine('Morning', 0xFF2DD4A8);
    final now = DateTime.now();
    final habitId = await habits.create(
      name: 'Journal',
      color: 0xFF9B6DFF,
      createdAt: DateTime(now.year, now.month, now.day - 9).toUtc(),
    );
    await habits.setHabitRoutine(habitId, routineId);
    for (var i = 0; i < 4; i++) {
      await habits.checkIn(
        habitId,
        formatDate(DateTime(now.year, now.month, now.day - i)),
      );
    }

    await pumpScreen(tester);
    await tester.scrollUntilVisible(find.text('Habit completion'), 200);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Habit completion'), findsOneWidget);
    expect(find.text('By routine'), findsOneWidget);
    expect(find.text('4 of 10 days'), findsOneWidget);
    expect(find.text('Habit: 1'), findsOneWidget);
    expect(find.text('Morning'), findsWidgets);
    await cleanup(tester);
  });

  testWidgets('the hero shows overall consistency and the weekday breakdown', (
    tester,
  ) async {
    final habits = HabitRepository(db);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final habitId = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    // Five tracked days (today-4 … today), two completed → 40%.
    await backdateHabit(habitId, today.subtract(const Duration(days: 4)));
    await habits.checkIn(habitId, formatDate(today));
    await habits.checkIn(
      habitId,
      formatDate(today.subtract(const Duration(days: 2))),
    );

    await pumpScreen(tester);

    expect(find.text('Consistency'), findsOneWidget);
    expect(find.text('40%'), findsOneWidget);
    expect(find.text('Weekday breakdown'), findsOneWidget);
    expect(find.byType(WeekdayBreakdownCard), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('the mood card splits completion by mood band and trends weeks', (
    tester,
  ) async {
    final habits = HabitRepository(db);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final habitId = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    await backdateHabit(habitId, today.subtract(const Duration(days: 10)));
    // One mood per day across all three bands, so the split has data.
    const moods = [1, 2, 3, 4, 5];
    for (var i = 0; i < moods.length; i++) {
      await habits.checkIn(
        habitId,
        formatDate(today.subtract(Duration(days: i))),
        mood: moods[i],
      );
    }

    await pumpScreen(tester);
    await tester.scrollUntilVisible(find.byType(MoodCard), 300);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Mood & completion'), findsOneWidget);
    expect(find.text('Low mood (1-2)'), findsOneWidget);
    expect(find.text('Okay mood (3)'), findsOneWidget);
    expect(find.text('Good mood (4-5)'), findsOneWidget);
    expect(find.byKey(const ValueKey('mood-trend')), findsOneWidget);
    expect(find.text('5 mood days'), findsOneWidget);
    expect(
      find.text(
        'Mood can be logged on any day, with or without a check-in; these '
        'rates describe the days with a mood.',
      ),
      findsOneWidget,
    );
    await cleanup(tester);
  });

  testWidgets('the stats app bar opens the daily journal', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.byKey(const ValueKey('stats-journal-open')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('How did today feel (optional)?'), findsOneWidget);
    expect(find.byType(M3ETextField), findsOneWidget);

    await cleanup(tester);
  });

  testWidgets('the mood card asks for more days below the minimum', (
    tester,
  ) async {
    final habits = HabitRepository(db);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final habitId = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    await backdateHabit(habitId, today.subtract(const Duration(days: 10)));
    for (var i = 0; i < 2; i++) {
      await habits.checkIn(
        habitId,
        formatDate(today.subtract(Duration(days: i))),
        mood: 3,
      );
    }

    await pumpScreen(tester);
    await tester.scrollUntilVisible(find.byType(MoodCard), 300);
    await tester.pump(const Duration(milliseconds: 400));

    final card = find.byType(MoodCard);
    expect(
      find.descendant(
        of: card,
        matching: find.text(
          'Record mood on a few more check-ins to see how it relates to '
          'completion.',
        ),
      ),
      findsOneWidget,
    );
    // No numbers at all: no percentages, no day count, no trend.
    expect(
      find.descendant(of: card, matching: find.textContaining('%')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: card,
        matching: find.byKey(const ValueKey('mood-trend')),
      ),
      findsNothing,
    );
    await cleanup(tester);
  });

  testWidgets('the year activity map aggregates across habits', (tester) async {
    final habits = HabitRepository(db);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    for (final name in ['Meditate', 'Read']) {
      final id = await habits.create(
        name: name,
        color: 0xFF2DD4A8,
        createdAt: today.subtract(const Duration(days: 30)).toUtc(),
      );
      await habits.checkIn(id, formatDate(today));
    }

    final semantics = tester.ensureSemantics();
    await pumpScreen(tester);
    await tester.scrollUntilVisible(find.byType(YearActivityHeatmap), 300);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Year activity'), findsOneWidget);
    expect(find.byType(YearActivityHeatmap), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Habit activity over the last year')),
      findsOneWidget,
    );

    semantics.dispose();
    await cleanup(tester);
  });
}
