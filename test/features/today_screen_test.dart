import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/format/app_format.dart';
import 'package:nowpill/core/router/app_router.dart';
import 'package:nowpill/core/time/now_provider.dart';
import 'package:nowpill/core/widgets/check_pill.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/features/habits/widgets/habit_week_strip.dart';
import 'package:nowpill/features/habits/widgets/milestone_ceremony.dart';
import 'package:nowpill/features/today/selected_day.dart';
import 'package:nowpill/features/today/today_screen.dart';
import 'package:nowpill/features/today/widgets/confetti_overlay.dart';
import 'package:nowpill/features/today/widgets/floating_pills.dart';
import 'package:nowpill/features/today/widgets/today_progress_ring.dart';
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
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const TodayScreen(), overrides: overrides));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  }

  testWidgets('?runner=1 with nothing to run stays on Today with a hint', (
    tester,
  ) async {
    await HabitRepository(db).create(name: 'Read', color: 0xFF2DD4A8);
    await tester.pumpWidget(wrap(const TodayScreen(initialRunner: true)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Nothing to run right now.'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('the Today row carries a week strip that backfills a past day', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'settings.weekStartsOnMonday': true,
    });
    final repo = HabitRepository(db);
    final id = await repo.create(
      name: 'Read',
      color: 0xFF2DD4A8,
      createdAt: DateTime(2026, 1, 1),
    );

    await pumpScreen(
      tester,
      overrides: [nowProvider.overrideWithValue(DateTime(2026, 12, 16, 9))],
    );

    expect(find.byType(HabitWeekStrip), findsWidgets);
    final monday = find.byKey(const ValueKey('week-day-2026-12-14')).first;
    await tester.ensureVisible(monday);
    await tester.tap(monday);
    await settle(tester);

    final checkins = await repo.getCheckins(id);
    expect(checkins.map((c) => c.date), contains('2026-12-14'));
    await cleanup(tester);
  });

  testWidgets('?runner=1 starts the runner for the next routine', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    final routine = await repo.createRoutine('Morning', 0xFF2DD4A8);
    for (final name in ['One', 'Two']) {
      final id = await repo.create(name: name, color: 0xFF2DD4A8);
      await repo.setHabitRoutine(id, routine);
    }
    final router = GoRouter(
      initialLocation: AppRoutes.today,
      routes: [
        GoRoute(
          path: AppRoutes.today,
          builder: (context, state) => const TodayScreen(initialRunner: true),
        ),
        GoRoute(
          path: AppRoutes.routineRunner,
          name: AppRouteNames.routineRunner,
          builder: (context, state) => Scaffold(
            body: Text('RUNNER ${state.pathParameters['routineId']}'),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(useMaterial3: true),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          builder: (context, child) =>
              M3ETheme(data: M3EThemeData.light(), child: child!),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('RUNNER $routine'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('initialRoutineId starts that routine, not the next one', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    final evening = await repo.createRoutine('Evening', 0xFF5B8DEF);
    for (final name in ['TV', 'Journal']) {
      final id = await repo.create(name: name, color: 0xFF5B8DEF);
      await repo.setHabitRoutine(id, evening);
    }
    final morning = await repo.createRoutine('Morning', 0xFF2DD4A8);
    for (final name in ['Meditate', 'Stretch']) {
      final id = await repo.create(name: name, color: 0xFF2DD4A8);
      await repo.setHabitRoutine(id, morning);
    }
    final router = GoRouter(
      initialLocation: AppRoutes.today,
      routes: [
        GoRoute(
          path: AppRoutes.today,
          builder: (context, state) =>
              TodayScreen(initialRunner: true, initialRoutineId: morning),
        ),
        GoRoute(
          path: AppRoutes.routineRunner,
          name: AppRouteNames.routineRunner,
          builder: (context, state) => Scaffold(
            body: Text('RUNNER ${state.pathParameters['routineId']}'),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(useMaterial3: true),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          builder: (context, child) =>
              M3ETheme(data: M3EThemeData.light(), child: child!),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('RUNNER $morning'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('a routine with <2 left opens its filtered habit list', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    final routine = await repo.createRoutine('Morning', 0xFF2DD4A8);
    final id = await repo.create(name: 'Meditate', color: 0xFF2DD4A8);
    await repo.setHabitRoutine(id, routine);
    final router = GoRouter(
      initialLocation: AppRoutes.today,
      routes: [
        GoRoute(
          path: AppRoutes.today,
          builder: (context, state) =>
              TodayScreen(initialRunner: true, initialRoutineId: routine),
        ),
        GoRoute(
          path: AppRoutes.routineRunner,
          name: AppRouteNames.routineRunner,
          builder: (context, state) => Scaffold(
            body: Text('RUNNER ${state.pathParameters['routineId']}'),
          ),
        ),
        GoRoute(
          path: AppRoutes.habits,
          builder: (context, state) =>
              Text('HABITS ${state.uri.queryParameters['routine']}'),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(useMaterial3: true),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          builder: (context, child) =>
              M3ETheme(data: M3EThemeData.light(), child: child!),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('HABITS $routine'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('a foreground runner link retargets to the new routine', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    final first = await repo.createRoutine('Morning', 0xFF2DD4A8);
    for (final name in ['A1', 'A2']) {
      final id = await repo.create(name: name, color: 0xFF2DD4A8);
      await repo.setHabitRoutine(id, first);
    }
    final second = await repo.createRoutine('Evening', 0xFF5B8DEF);
    for (final name in ['B1', 'B2']) {
      final id = await repo.create(name: name, color: 0xFF5B8DEF);
      await repo.setHabitRoutine(id, second);
    }
    final router = GoRouter(
      initialLocation: '/today?runner=1&routine=$first',
      routes: [
        GoRoute(
          path: AppRoutes.today,
          builder: (context, state) => TodayScreen(
            initialRunner: state.uri.queryParameters['runner'] == '1',
            initialRoutineId: int.tryParse(
              state.uri.queryParameters['routine'] ?? '',
            ),
          ),
        ),
        GoRoute(
          path: AppRoutes.routineRunner,
          name: AppRouteNames.routineRunner,
          builder: (context, state) => Scaffold(
            body: Text('RUNNER ${state.pathParameters['routineId']}'),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(useMaterial3: true),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          builder: (context, child) =>
              M3ETheme(data: M3EThemeData.light(), child: child!),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('RUNNER $first'), findsOneWidget);

    // The same link while the app is already open: the shell keeps the page
    // state, so only didUpdateWidget can start the new routine.
    router.go('/today?runner=1&routine=$second');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('RUNNER $second'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('a foreground runner link with <2 left opens the habit list', (
    tester,
  ) async {
    final repo = HabitRepository(db);
    final routine = await repo.createRoutine('Morning', 0xFF2DD4A8);
    final id = await repo.create(name: 'Meditate', color: 0xFF2DD4A8);
    await repo.setHabitRoutine(id, routine);
    final router = GoRouter(
      initialLocation: AppRoutes.today,
      routes: [
        GoRoute(
          path: AppRoutes.today,
          builder: (context, state) => TodayScreen(
            initialRunner: state.uri.queryParameters['runner'] == '1',
            initialRoutineId: int.tryParse(
              state.uri.queryParameters['routine'] ?? '',
            ),
          ),
        ),
        GoRoute(
          path: AppRoutes.routineRunner,
          name: AppRouteNames.routineRunner,
          builder: (context, state) => Scaffold(
            body: Text('RUNNER ${state.pathParameters['routineId']}'),
          ),
        ),
        GoRoute(
          path: AppRoutes.habits,
          builder: (context, state) =>
              Text('HABITS ${state.uri.queryParameters['routine']}'),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(useMaterial3: true),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          builder: (context, child) =>
              M3ETheme(data: M3EThemeData.light(), child: child!),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    router.go('/today?runner=1&routine=$routine');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('HABITS $routine'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('empty state shows floating pills and ring at zero', (
    tester,
  ) async {
    await pumpScreen(tester);
    expect(find.byType(FloatingPills), findsOneWidget);
    expect(find.text('A clear day ahead'), findsOneWidget);
    expect(find.text('0/0'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('empty-state center shape spins visibly', (tester) async {
    await pumpScreen(tester);
    final center = find.byKey(const Key('floating-pills-center'));
    expect(center, findsOneWidget);
    // m11 of a Z-rotation is cos(angle); it drops as the shape turns.
    final before = tester.widget<Transform>(center).transform.storage[0];
    await tester.pump(const Duration(seconds: 1));
    final after = tester.widget<Transform>(center).transform.storage[0];
    expect(after, lessThan(before));

    // The center glyph counter-rotates, so it stays upright while the shape
    // spins: its sine term is the negative of the container's.
    final glyph = find.byKey(const Key('floating-pills-center-icon'));
    expect(glyph, findsOneWidget);
    final shape = tester.widget<Transform>(center).transform.storage;
    final icon = tester.widget<Transform>(glyph).transform.storage;
    expect(icon[1], closeTo(-shape[1], 1e-6));
    await cleanup(tester);
  });

  testWidgets('habits section renders due habits', (tester) async {
    final habits = HabitRepository(db);

    await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    await habits.create(name: 'Read', color: 0xFF5B8DEF);

    await pumpScreen(tester);

    // Meditate is the Up Next habit, so it renders in the card and its tile.
    expect(find.text('Meditate'), findsNWidgets(2));
    expect(find.text('Read'), findsOneWidget);
    expect(find.text('0/2'), findsOneWidget);
    expect(find.text('2 to go · 0 done'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('completion updates ring then celebrates', (tester) async {
    final habits = HabitRepository(db);

    final habitId = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    await habits.create(name: 'Read', color: 0xFF5B8DEF);

    await pumpScreen(tester);
    expect(find.text('0/2'), findsOneWidget);
    expect(find.text('All done for today!'), findsNothing);

    // Check in one habit (the first match is the Up Next card's pill).
    await tester.tap(find.bySemanticsLabel('Check in Meditate').first);
    await settle(tester);
    expect(find.text('1/2'), findsOneWidget);
    expect(find.text('All done for today!'), findsNothing);

    // Check in the second habit -> all done, celebration fires.
    await tester.tap(find.bySemanticsLabel('Check in Read').first);
    await settle(tester);
    expect(find.text('2/2'), findsOneWidget);
    expect(find.text('all done!'), findsOneWidget);
    expect(find.text('All done for today!'), findsOneWidget);
    expect(find.text('Everything done — enjoy your day!'), findsOneWidget);
    final confetti = tester.widget<ConfettiOverlay>(
      find.byType(ConfettiOverlay),
    );
    expect(confetti.playToken, greaterThan(0));
    expect(
      tester
          .widget<TodayProgressRing>(find.byType(TodayProgressRing))
          .celebrate,
      isTrue,
    );

    // Undo one check-in -> celebration stops.
    await tester.tap(find.bySemanticsLabel('Undo check-in for Read'));
    await settle(tester);
    expect(find.text('1/2'), findsOneWidget);
    expect(find.text('All done for today!'), findsNothing);

    // Undo the other check-in -> back to zero.
    await tester.tap(find.bySemanticsLabel('Undo check-in for Meditate'));
    await settle(tester);
    expect(find.text('0/2'), findsOneWidget);

    final checkins = await habits.getCheckins(habitId);
    expect(checkins, isEmpty);
    await cleanup(tester);
  });

  testWidgets('weekly-target habit appears every day', (tester) async {
    final habits = HabitRepository(db);
    final now = DateTime.now();
    // Ensure today is NOT a scheduled weekday for a weekdays habit, but the
    // weekly-target habit must still appear.
    await habits.create(
      name: 'Journal',
      color: 0xFF9B6DFF,
      scheduleType: HabitScheduleType.weeklyTarget,
      targetPerWeek: 3,
    );
    final otherDay = (now.weekday % 7) + 1; // a weekday that is not today
    await habits.create(
      name: 'Sauna',
      color: 0xFFFF6B5E,
      scheduleType: HabitScheduleType.weekdays,
      weekdays: [otherDay],
    );

    await pumpScreen(tester);
    // Journal is Up Next, so it renders in the card and its tile.
    expect(find.text('Journal'), findsNWidgets(2));
    expect(find.text('Sauna'), findsNothing);
    await cleanup(tester);
  });

  testWidgets('a seventh check-in opens the milestone ceremony once', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final habits = HabitRepository(db);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final habitId = await habits.create(
      name: 'Meditate',
      color: 0xFF2DD4A8,
      createdAt: today.subtract(const Duration(days: 6)),
    );
    for (var i = 1; i <= 6; i++) {
      await habits.checkIn(
        habitId,
        formatDate(today.subtract(Duration(days: i))),
      );
    }

    await pumpScreen(tester);
    expect(find.byType(MilestoneCeremony), findsNothing);
    await tester.tap(find.bySemanticsLabel('Check in Meditate').first);
    await settle(tester);
    await settle(tester);
    expect(find.byType(MilestoneCeremony), findsOneWidget);
    expect(find.text('7 days of showing up'), findsOneWidget);

    // Dismiss, undo, and check in again: the milestone is consumed, so the
    // ceremony does not replay.
    await tester.tap(find.byKey(const ValueKey('milestone-ceremony-dismiss')));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Undo check-in for Meditate'));
    await settle(tester);
    expect(find.byType(MilestoneCeremony), findsNothing);
    await tester.tap(find.bySemanticsLabel('Check in Meditate').first);
    await settle(tester);
    expect(find.byType(MilestoneCeremony), findsNothing);
    await cleanup(tester);
  });

  testWidgets('dashboard has no create FAB (creation lives on Habits)', (
    tester,
  ) async {
    await pumpScreen(tester);
    expect(find.byType(FloatingPills), findsOneWidget);
    expect(find.byType(M3EFabMenu), findsNothing);
    expect(find.byType(M3ETextField), findsNothing);
    await cleanup(tester);
  });

  testWidgets('app bar date follows the selected day', (tester) async {
    await tester.pumpWidget(
      wrap(
        const TodayScreen(),
        overrides: [
          selectedDayProvider.overrideWith(
            () => _PinnedSelectedDay(DateTime(2026, 11, 29)),
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final context = tester.element(find.byType(TodayScreen));
    final label = AppFormat.weekdayDay(
      DateTime(2026, 11, 29),
      Localizations.localeOf(context).toLanguageTag(),
    );
    expect(find.text(label), findsWidgets);
    await cleanup(tester);
  });

  testWidgets('a past day is browse-only', (tester) async {
    final habits = HabitRepository(db);
    final past = DateTime(2026, 11, 29);
    final openId = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    final doneId = await habits.create(name: 'Read', color: 0xFF5B8DEF);
    await habits.checkIn(doneId, formatDate(past));
    tester.view.physicalSize = const Size(420, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrap(
        const TodayScreen(),
        overrides: [
          selectedDayProvider.overrideWith(() => _PinnedSelectedDay(past)),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // No interactive check controls, only static state icons.
    expect(find.byType(CheckPill), findsNothing);
    expect(find.bySemanticsLabel('Check in Meditate'), findsNothing);
    final openStateIcon = find.descendant(
      of: find.byKey(ValueKey('today-habit-$openId')),
      matching: find.byIcon(M3EIcons.radio_button_unchecked),
    );
    expect(openStateIcon, findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(ValueKey('today-habit-$doneId')),
        matching: find.byIcon(M3EIcons.check_circle),
      ),
      findsOneWidget,
    );

    // Tapping the static icon records nothing.
    await tester.tap(openStateIcon);
    await settle(tester);
    expect(await habits.getCheckins(openId), isEmpty);
    expect((await habits.getCheckins(doneId)).map((c) => c.date), [
      formatDate(past),
    ]);
    await cleanup(tester);
  });

  testWidgets('quit habit relapse action is hidden on a past day', (
    tester,
  ) async {
    final id = await HabitRepository(db)
        .create(name: 'Quit', color: 0xFFFF6B5E, kind: HabitKind.quit);
    final quitCard = find.byKey(ValueKey('today-quit-$id'));
    final relapseIcon = find.descendant(
      of: quitCard,
      matching: find.byIcon(M3EIcons.error),
    );
    await pumpScreen(tester);
    expect(relapseIcon, findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(TodayScreen)),
    );
    container
        .read(selectedDayProvider.notifier)
        .select(DateTime.now().subtract(const Duration(days: 1)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(relapseIcon, findsNothing);
    await cleanup(tester);
  });

  testWidgets('the redundant Habits section heading is gone', (tester) async {
    await HabitRepository(db).create(name: 'Water', color: 0xFF00B4D8);
    await pumpScreen(tester);
    expect(find.text('Habits'), findsNothing);
    await cleanup(tester);
  });

  testWidgets('browsing another day disables check-ins', (tester) async {
    final habits = HabitRepository(db);
    final id = await habits.create(name: 'Water', color: 0xFF00B4D8);
    await pumpScreen(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TodayScreen)),
    );
    container
        .read(selectedDayProvider.notifier)
        .select(DateTime.now().subtract(const Duration(days: 1)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.descendant(
        of: find.byKey(ValueKey('today-habit-$id')),
        matching: find.byType(CheckPill),
      ),
      findsNothing,
    );
    expect(await habits.getCheckins(id), isEmpty);
    await cleanup(tester);
  });

  testWidgets('Today has no week carousel and no calendar action', (
    tester,
  ) async {
    await pumpScreen(tester);
    // The carousel was the only PageView on Today; its widget is gone, so the
    // regression check is at the PageView level.
    expect(find.byType(PageView), findsNothing);
    expect(find.byIcon(M3EIcons.calendar_month_outlined), findsNothing);
    await cleanup(tester);
  });

  testWidgets('swiping a habit row is disabled on another day', (tester) async {
    final habits = HabitRepository(db);
    final id = await habits.create(name: 'Water', color: 0xFF00B4D8);
    await pumpScreen(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TodayScreen)),
    );
    container
        .read(selectedDayProvider.notifier)
        .select(DateTime.now().subtract(const Duration(days: 1)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final row = find.byKey(ValueKey('today-habit-$id'));
    final dismissible = tester.widget<Dismissible>(
      find.ancestor(of: row, matching: find.byType(Dismissible)),
    );
    expect(dismissible.direction, DismissDirection.none);

    await tester.drag(row, const Offset(300, 0));
    await settle(tester);
    expect(await habits.getCheckins(id), isEmpty);
    await cleanup(tester);
  });

  testWidgets('read-only habit rows render at 2x text', (tester) async {
    final id = await HabitRepository(db)
        .create(name: 'Water', color: 0xFF00B4D8);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(() => tester.platformDispatcher.textScaleFactorTestValue = 1.0);
    tester.view.physicalSize = const Size(420, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrap(
        const TodayScreen(),
        overrides: [
          selectedDayProvider.overrideWith(
            () => _PinnedSelectedDay(DateTime(2026, 11, 29)),
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    expect(
      find.descendant(
        of: find.byKey(ValueKey('today-habit-$id')),
        matching: find.byIcon(M3EIcons.radio_button_unchecked),
      ),
      findsOneWidget,
    );
    await cleanup(tester);
  });

  testWidgets('the header ring is compact and shows the fraction only', (
    tester,
  ) async {
    await HabitRepository(db).create(name: 'Read', color: 0xFF2DD4A8);
    await pumpScreen(tester);

    final ring = find.byType(TodayProgressRing);
    expect(tester.widget<TodayProgressRing>(ring).size, 96);
    expect(
      find.descendant(of: ring, matching: find.text('0/1')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: ring, matching: find.text('done today')),
      findsNothing,
    );
    await cleanup(tester);
  });

  testWidgets('the header date only shows when the app bar cannot', (
    tester,
  ) async {
    await pumpScreen(tester);
    final locale = Localizations.localeOf(
      tester.element(find.byType(TodayScreen)),
    ).toLanguageTag();
    final fullDate = AppFormat.fullDate(DateTime.now(), locale);
    expect(find.text(fullDate), findsNothing);

    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpScreen(tester);
    expect(find.text(fullDate), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('the Up Next card is compact', (tester) async {
    await HabitRepository(db).create(name: 'Meditate', color: 0xFF2DD4A8);
    await pumpScreen(tester);

    final card = find.byKey(const Key('up-next-card'));
    expect(card, findsOneWidget);
    expect(tester.getSize(card).height, lessThan(100));
    await cleanup(tester);
  });
}

class _PinnedSelectedDay extends SelectedDayNotifier {
  _PinnedSelectedDay(this.day);

  final DateTime day;

  @override
  DateTime? build() => dateOnly(day);
}
