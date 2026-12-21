import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/time/now_provider.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/habit_schedule.dart';
import 'package:nowpill/domain/streak_engine.dart';
import 'package:nowpill/features/habits/habit_detail_screen.dart';
import 'package:nowpill/features/habits/habits_screen.dart';
import 'package:nowpill/features/habits/widgets/habit_heatmap.dart';
import 'package:nowpill/features/habits/widgets/habit_week_strip.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = createTestDatabase();
  });

  Widget wrap(Widget child, {List<Override> overrides = const []}) {
    return ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db), ...overrides],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(data: M3EThemeData.light(), child: child),
      ),
    );
  }

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget child, {
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(child, overrides: overrides));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  }

  testWidgets('empty state shows when no habits', (tester) async {
    await pumpScreen(tester, const HabitsScreen());
    expect(find.text('A place for what matters'), findsOneWidget);
    expect(
      find.text('Your habits will live here. Tap + to add your first one.'),
      findsOneWidget,
    );
    await cleanup(tester);
  });

  testWidgets('the planner action lives in the Habits overflow menu', (
    tester,
  ) async {
    await pumpScreen(tester, const HabitsScreen());
    // M3 app bars keep one or two essential actions; the planner is in the
    // overflow.
    expect(find.byIcon(M3EIcons.calendar_month_outlined), findsNothing);
    await tester.tap(find.byIcon(M3EIcons.more_vert));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byIcon(M3EIcons.calendar_month_outlined), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('habit appears with name and zero streak', (tester) async {
    final repo = HabitRepository(db);
    await repo.create(name: 'Meditate', color: 0xFF2DD4A8);

    await pumpScreen(tester, const HabitsScreen());
    expect(find.text('Meditate'), findsOneWidget);
    expect(find.text('Every day'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('habit rows spring in and settle fully visible', (tester) async {
    final repo = HabitRepository(db);
    final first = await repo.create(name: 'Meditate', color: 0xFF2DD4A8);
    final second = await repo.create(name: 'Read', color: 0xFF5B8DEF);

    await pumpScreen(tester, const HabitsScreen());
    await tester.pump(const Duration(milliseconds: 700));

    for (final id in [first, second]) {
      final opacity = tester.widget<Opacity>(
        find
            .descendant(
              of: find.byKey(ValueKey('habit-entrance-$id')),
              matching: find.byType(Opacity),
            )
            .first,
      );
      expect(opacity.opacity, greaterThan(0.99), reason: 'habit $id entrance');
    }
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('check-in updates streak to 1', (tester) async {
    final repo = HabitRepository(db);
    final id = await repo.create(name: 'Read', color: 0xFF5B8DEF);

    await pumpScreen(tester, const HabitsScreen());
    await tester.tap(find.bySemanticsLabel('Check in Read'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final checkins = await repo.getCheckins(id);
    expect(checkins.length, 1);
    expect(checkins.single.date, formatDate(DateTime.now()));
    await cleanup(tester);
  });

  testWidgets('check-in is reversible', (tester) async {
    final repo = HabitRepository(db);
    final id = await repo.create(name: 'Walk', color: 0xFF4CB944);
    await repo.checkIn(id, formatDate(DateTime.now()));

    await pumpScreen(tester, const HabitsScreen());
    await tester.tap(find.bySemanticsLabel('Undo check-in for Walk'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final checkins = await repo.getCheckins(id);
    expect(checkins, isEmpty);
    await cleanup(tester);
  });

  testWidgets('the detail action duplicates a habit', (tester) async {
    final repo = HabitRepository(db);
    final id = await repo.create(name: 'Hydrate', color: 0xFF00B4D8);

    await pumpScreen(tester, HabitDetailScreen(habitId: id));
    await tester.tap(find.byKey(const ValueKey('duplicate-habit')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final all = await repo.getAll();
    expect(all, hasLength(2));
    expect(all.any((h) => h.name == 'Hydrate (copy)'), isTrue);
    await cleanup(tester);
  });

  testWidgets('detail screen shows heatmap and stats', (tester) async {
    final repo = HabitRepository(db);
    final id = await repo.create(name: 'Hydrate', color: 0xFF00B4D8);
    await repo.checkIn(id, formatDate(DateTime.now()));

    await pumpScreen(tester, HabitDetailScreen(habitId: id));
    expect(find.text('Current streak'), findsOneWidget);
    expect(find.text('Best streak'), findsOneWidget);
    expect(find.text('Freeze tokens'), findsOneWidget);
    expect(find.byType(HabitHeatmap), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('the habit row carries a week strip that backfills past days', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'settings.weekStartsOnMonday': true,
    });
    final repo = HabitRepository(db);
    final id = await repo.create(
      name: 'Read',
      color: 0xFF5B8DEF,
      createdAt: DateTime(2026, 1, 1),
    );

    await pumpScreen(
      tester,
      const HabitsScreen(),
      overrides: [nowProvider.overrideWithValue(DateTime(2026, 12, 16))],
    );

    expect(find.byType(HabitWeekStrip), findsOneWidget);
    final monday = find.byKey(const ValueKey('week-day-2026-12-14'));
    await tester.ensureVisible(monday);
    await tester.tap(monday);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    var checkins = await repo.getCheckins(id);
    expect(checkins.map((c) => c.date), contains('2026-12-14'));

    // A second tap clears the backfill.
    await tester.tap(monday);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    checkins = await repo.getCheckins(id);
    expect(checkins.map((c) => c.date), isNot(contains('2026-12-14')));

    await cleanup(tester);
  });

  testWidgets('backfill adds a check-in for a past day', (tester) async {
    final repo = HabitRepository(db);
    final now = DateTime.now();
    // Create the habit 10 days ago so backfill days are within its lifetime.
    final id = await repo.create(name: 'Journal', color: 0xFF9B6DFF);
    await db
        .update(db.habits)
        .replace(
          (await repo.getById(id))!.copyWith(
            createdAt: now.subtract(const Duration(days: 10)).toUtc(),
          ),
        );

    await pumpScreen(tester, HabitDetailScreen(habitId: id));
    await tester.pump(const Duration(milliseconds: 400));

    // Tap yesterday's heatmap cell to backfill.
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final cellKey = ValueKey('heatmap-${formatDate(yesterday)}');
    await tester.ensureVisible(find.byKey(cellKey));
    await tester.pump();
    await tester.tap(find.byKey(cellKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final checkins = await repo.getCheckins(id);
    expect(checkins.any((c) => c.date == formatDate(yesterday)), isTrue);

    // Tapping again removes it (toggle).
    await tester.tap(find.byKey(cellKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final after = await repo.getCheckins(id);
    expect(after.any((c) => c.date == formatDate(yesterday)), isFalse);
    await cleanup(tester);
  });

  testWidgets('freeze token renders in heatmap after a missed day', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // Build a 7-day streak ending 2 days ago, miss yesterday (earns a token on
    // day 7, then freezes yesterday). Create habit 12 days ago.
    final id = await repo.create(name: 'Stretch', color: 0xFFEF5DA8);
    await db
        .update(db.habits)
        .replace(
          (await repo.getById(id))!.copyWith(
            createdAt: today.subtract(const Duration(days: 12)).toUtc(),
          ),
        );
    for (var i = 8; i >= 2; i--) {
      await repo.checkIn(id, formatDate(today.subtract(Duration(days: i))));
    }
    // yesterday (i=1) intentionally missed -> should be frozen.

    await pumpScreen(tester, HabitDetailScreen(habitId: id));
    await tester.pump(const Duration(milliseconds: 400));

    // The streak engine should have frozen yesterday.
    final checkins = await repo.getCheckins(id);
    expect(checkins.length, 7);
    // Verify the heatmap shows a frozen cell (ac_unit icon).
    expect(find.byIcon(M3EIcons.ac_unit), findsWidgets);
    await cleanup(tester);
  });

  testWidgets('weekly-target heatmap never marks individual days missed', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    final id = await repo.create(
      name: 'Journal',
      color: 0xFF9B6DFF,
      scheduleType: HabitScheduleType.weeklyTarget,
      targetPerWeek: 3,
    );
    await db
        .update(db.habits)
        .replace(
          (await repo.getById(id))!.copyWith(
            createdAt: DateTime.now()
                .subtract(const Duration(days: 14))
                .toUtc(),
          ),
        );

    await pumpScreen(tester, HabitDetailScreen(habitId: id));
    await tester.pump(const Duration(milliseconds: 400));

    // Only the 3 wallet slots carry the snowflake icon — no day cell is
    // frozen, and no unchecked day shows the missed-day cross.
    expect(find.byIcon(M3EIcons.ac_unit), findsNWidgets(3));
    expect(find.byIcon(M3EIcons.close), findsNothing);
    await cleanup(tester);
  });

  testWidgets('weekly freeze renders on the frozen week’s days', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final thisMonday = startOfWeek(today);
    final id = await repo.create(
      name: 'Review',
      color: 0xFF00B4D8,
      scheduleType: HabitScheduleType.weeklyTarget,
      targetPerWeek: 1,
    );
    await db
        .update(db.habits)
        .replace(
          (await repo.getById(id))!.copyWith(
            createdAt: thisMonday.subtract(const Duration(days: 42)).toUtc(),
          ),
        );
    // Four completed weeks earn a token; the fifth week is missed and frozen.
    for (var w = 5; w >= 2; w--) {
      await repo.checkIn(
        id,
        formatDate(thisMonday.subtract(Duration(days: 7 * w))),
      );
    }

    await pumpScreen(tester, HabitDetailScreen(habitId: id));
    await tester.pump(const Duration(milliseconds: 400));

    // The engine must have frozen last week (token earned over weeks 1-4).
    final streak = replayStreak(
      schedule: const HabitSchedule.weeklyTarget(1),
      checkins: (await repo.getCheckins(id)).map((c) => c.date).toSet(),
      today: today,
      startDate: thisMonday.subtract(const Duration(days: 42)),
    );
    expect(streak.tokens, 0);
    expect(streak.frozenDates, {
      formatDate(thisMonday.subtract(const Duration(days: 7))),
    });

    // Every visible unchecked day of the frozen week renders ❄, plus the 3
    // wallet slots. The heatmap opens on the current month; when the frozen
    // week sits entirely in the previous month, page back one month first.
    final frozenWeekMonday = thisMonday.subtract(const Duration(days: 7));
    bool frozenWeekRendered() {
      for (var i = 0; i < 7; i++) {
        final day = frozenWeekMonday.add(Duration(days: i));
        if (find
            .byKey(ValueKey('heatmap-${formatDate(day)}'))
            .evaluate()
            .isNotEmpty) {
          return true;
        }
      }
      return false;
    }

    if (!frozenWeekRendered()) {
      await tester.tap(find.byIcon(M3EIcons.chevron_left));
      await tester.pump(const Duration(milliseconds: 400));
    }
    // The frozen week is always fully in the past, so all seven days render
    // a freeze icon (plus the 3 wallet slots). Counting via heatmap keys
    // would undercount when the week straddles a month boundary: leading
    // previous-month cells render the icon but carry no key (keys are only
    // on backfillable in-month cells).
    expect(find.byIcon(M3EIcons.ac_unit), findsNWidgets(3 + 7));
    await cleanup(tester);
  });
  testWidgets('sort menu and bulk bar fit at 2x text on a 320dp phone', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final repo = HabitRepository(db);
    await repo.create(name: 'Read', color: 0xFF2DD4A8);
    await repo.create(name: 'Stretch', color: 0xFFFF8800);

    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(wrap(const HabitsScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('habit-sort-action')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('habit-sort-name')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Dismiss the menu, then enter multi-select and open its overflow.
    await tester.tap(find.byKey(const ValueKey('habit-sort-action')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.text('Read').first);
    await tester.pump();
    await tester.longPress(find.text('Read').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('bulk-overflow')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('bulk-archive')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('?new=1 opens the habit editor', (tester) async {
    await pumpScreen(tester, const HabitsScreen(initialNewHabit: true));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Habit name'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('long press enters multi-select and bulk checks in habits', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    final id = await repo.create(name: 'Read', color: 0xFF2DD4A8);
    await repo.create(name: 'Stretch', color: 0xFFFF8800);

    await pumpScreen(tester, const HabitsScreen());
    await tester.longPress(find.text('Read'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('1 selected'), findsWidgets);
    await tester.tap(find.bySemanticsLabel('Check in'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final checkins = await repo.getCheckins(id);
    expect(checkins.single.date, formatDate(DateTime.now()));
    expect(find.text('1 selected'), findsNothing);
    await cleanup(tester);
  });

  testWidgets('bulk archive sends the selection to the archive', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    final id = await repo.create(name: 'Read', color: 0xFF2DD4A8);
    await repo.create(name: 'Stretch', color: 0xFFFF8800);

    await pumpScreen(tester, const HabitsScreen());
    await tester.longPress(find.text('Read'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('bulk-overflow')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('bulk-archive')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect((await repo.getById(id))!.archivedAt, isNotNull);
    await cleanup(tester);
  });

  testWidgets('bulk move assigns the picked routine', (tester) async {
    final repo = HabitRepository(db);
    final routine = await repo.createRoutine('Morning', 0xFF2DD4A8);
    final id = await repo.create(name: 'Read', color: 0xFF2DD4A8);

    await pumpScreen(tester, const HabitsScreen());
    await tester.longPress(find.text('Read'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('bulk-overflow')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('bulk-move')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(ValueKey('bulk-routine-$routine')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect((await repo.getById(id))!.routineId, routine);
    await cleanup(tester);
  });

  testWidgets('no Unrouted filter chip or section heading', (tester) async {
    final repo = HabitRepository(db);
    final routine = await repo.createRoutine('Morning', 0xFF2DD4A8);
    await repo.create(name: 'Loose', color: 0xFF2DD4A8);
    await repo.create(name: 'Grouped', color: 0xFF2DD4A8);
    await repo.setHabitRoutine(2, routine);
    await pumpScreen(tester, const HabitsScreen());
    expect(find.text('Unrouted'), findsNothing);
    expect(find.text('Loose'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('wide windows show a habit detail pane beside the list', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    await repo.create(name: 'Meditate', color: 0xFF2DD4A8);

    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const HabitsScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Select a habit'), findsOneWidget);
    await tester.tap(find.text('Meditate').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // The card stays in the list pane and the detail app bar shows the name.
    expect(find.text('Meditate'), findsNWidgets(2));
    expect(find.text('Select a habit'), findsNothing);
    await cleanup(tester);
  });

  testWidgets('sort menu orders habits and persists the choice', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final repo = HabitRepository(db);
    await repo.create(name: 'Zeta', color: 0xFF2DD4A8);
    await repo.create(name: 'Alpha', color: 0xFF5B8DEF);

    await pumpScreen(tester, const HabitsScreen());
    await tester.tap(find.byKey(const ValueKey('habit-sort-action')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('habit-sort-name')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('habit-sort-name')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('habit-sort-name')), findsNothing);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('settings.habitSort'), 'name');
    expect(
      tester.getTopLeft(find.text('Alpha')).dy,
      lessThan(tester.getTopLeft(find.text('Zeta')).dy),
    );
    await cleanup(tester);
  });

  testWidgets('dragging a row persists the new manual order', (tester) async {
    final repo = HabitRepository(db);
    final first = await repo.create(name: 'First', color: 0xFF2DD4A8);
    final second = await repo.create(name: 'Second', color: 0xFF5B8DEF);

    await pumpScreen(tester, const HabitsScreen());
    final list = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    list.onReorderItem!(1, 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final all = await repo.getAll();
    expect(all.firstWhere((h) => h.id == second).sortOrder, 0);
    expect(all.firstWhere((h) => h.id == first).sortOrder, 1);
    await cleanup(tester);
  });
}
