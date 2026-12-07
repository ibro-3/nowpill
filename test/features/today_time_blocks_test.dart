import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/features/habits/habits_screen.dart';
import 'package:nowpill/features/today/today_providers.dart';
import 'package:nowpill/features/today/today_screen.dart';
import 'package:nowpill/features/today/today_view_model.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Task 4: Today time-of-day blocks (sections per routine, current block
/// highlighted) and the explicit Skip action with undo.
void main() {
  late AppDatabase db;
  late HabitRepository habits;

  setUp(() {
    db = createTestDatabase();
    habits = HabitRepository(db);
  });

  Widget wrap(
    Widget child, {
    List<Override> overrides = const [],
    Locale locale = const Locale('en'),
  }) {
    return ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db), ...overrides],
      child: MaterialApp(
        locale: locale,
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
    Size size = const Size(420, 1200),
    Locale locale = const Locale('en'),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrap(const TodayScreen(), overrides: overrides, locale: locale),
    );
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

  /// Creates a routine with a persisted time block (06:00–10:00 style).
  Future<int> blockedRoutine(
    String name,
    int startMinute,
    int endMinute,
  ) async {
    final id = await habits.createRoutine(name, 0xFF2DD4A8);
    final routine = (await habits.getAllRoutines()).singleWhere(
      (r) => r.id == id,
    );
    await habits.updateRoutine(
      routine.copyWith(
        startMinute: Value(startMinute),
        endMinute: Value(endMinute),
      ),
    );
    return id;
  }

  testWidgets(
    'Today auto-expands current block section and still lists Any-time habits',
    (tester) async {
      final morning = await blockedRoutine('Morning', 6 * 60, 10 * 60);
      final evening = await blockedRoutine('Evening', 18 * 60, 22 * 60);
      final meditate = await habits.create(name: 'Meditate', color: 1);
      await habits.setHabitRoutine(meditate, morning);
      final stretch = await habits.create(name: 'Stretch', color: 2);
      await habits.setHabitRoutine(stretch, evening);
      await habits.create(name: 'Read', color: 3);

      await pumpScreen(
        tester,
        overrides: [
          todayNowProvider.overrideWith(
            (ref) => Stream.value(DateTime(2026, 12, 7, 7, 30)),
          ),
        ],
      );

      // Current block (Morning at 07:30) is expanded and badged; the other
      // blocked section stays expanded too (nothing is hidden by default).
      expect(find.text('Morning'), findsOneWidget);
      expect(find.text('Now'), findsOneWidget);
      expect(find.text('Meditate'), findsOneWidget);
      expect(find.text('Evening'), findsOneWidget);
      expect(find.text('Stretch'), findsOneWidget);
      expect(find.text('Any time'), findsOneWidget);
      expect(find.text('Read'), findsOneWidget);

      // Sections stack in block order: Morning before Evening before Any time.
      final morningY = tester.getTopLeft(find.text('Morning')).dy;
      final eveningY = tester.getTopLeft(find.text('Evening')).dy;
      final anyTimeY = tester.getTopLeft(find.text('Any time')).dy;
      expect(morningY, lessThan(eveningY));
      expect(eveningY, lessThan(anyTimeY));

      await cleanup(tester);
    },
  );

  testWidgets(
    'Today badge follows the ticking clock in one scope (07:30 -> 10:30 -> 18:30)',
    (tester) async {
      final morning = await blockedRoutine('Morning', 6 * 60, 10 * 60);
      final evening = await blockedRoutine('Evening', 18 * 60, 22 * 60);
      final meditate = await habits.create(name: 'Meditate', color: 1);
      await habits.setHabitRoutine(meditate, morning);
      final stretch = await habits.create(name: 'Stretch', color: 2);
      await habits.setHabitRoutine(stretch, evening);

      // One ProviderScope, one advancing fake clock: the badge must move
      // without recreating the scope.
      final clock = StreamController<DateTime>.broadcast();
      await pumpScreen(
        tester,
        overrides: [todayNowProvider.overrideWith((ref) => clock.stream)],
      );

      clock.add(DateTime(2026, 12, 7, 7, 30));
      await settle(tester);
      expect(find.text('Morning'), findsOneWidget);
      expect(find.text('Evening'), findsOneWidget);
      expect(find.text('Now'), findsOneWidget);
      final morningY = tester.getTopLeft(find.text('Morning')).dy;
      final eveningY = tester.getTopLeft(find.text('Evening')).dy;
      final morningBadgeY = tester.getTopLeft(find.text('Now')).dy;
      expect(morningBadgeY, greaterThan(morningY - 4));
      expect(morningBadgeY, lessThan(eveningY));

      // Past the Morning block's end (10:00): no block is current.
      clock.add(DateTime(2026, 12, 7, 10, 30));
      await settle(tester);
      expect(find.text('Now'), findsNothing);

      // Inside the Evening block: the badge has moved to that section.
      clock.add(DateTime(2026, 12, 7, 18, 30));
      await settle(tester);
      expect(find.text('Now'), findsOneWidget);
      final eveningBadgeY = tester.getTopLeft(find.text('Now')).dy;
      expect(eveningBadgeY, greaterThan(eveningY - 4));
      expect(eveningBadgeY, greaterThan(morningBadgeY));

      await cleanup(tester);
      await clock.close();
    },
  );

  testWidgets('Skip today removes habit from due list and undo restores it', (
    tester,
  ) async {
    final meditate = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    await habits.create(name: 'Read', color: 0xFF5B8DEF);

    await pumpScreen(tester);
    expect(find.text('Meditate'), findsOneWidget);

    // Long-press the due tile, then confirm Skip in the dialog.
    await tester.longPress(find.text('Meditate'));
    await settle(tester);
    expect(find.byKey(const Key('skip-today-confirm')), findsOneWidget);
    await tester.tap(find.byKey(const Key('skip-today-confirm')));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Meditate'), findsNothing);
    expect(find.text('Read'), findsOneWidget);
    final skips = await habits.getSkips(meditate);
    expect(skips.map((s) => s.date), [formatDate(DateTime.now())]);

    // Undo snackbar restores the habit to the due list.
    expect(find.text('Undo'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Meditate'), findsOneWidget);
    expect(await habits.getSkips(meditate), isEmpty);

    await cleanup(tester);
  });

  testWidgets('320dp RTL: block sections do not overflow at 2x text', (
    tester,
  ) async {
    final morning = await blockedRoutine('Morning', 6 * 60, 10 * 60);
    final evening = await blockedRoutine('Evening', 18 * 60, 22 * 60);
    final meditate = await habits.create(
      name: 'Meditate deeply every morning',
      color: 1,
    );
    await habits.setHabitRoutine(meditate, morning);
    final stretch = await habits.create(name: 'Stretch before bed', color: 2);
    await habits.setHabitRoutine(stretch, evening);
    await habits.create(name: 'Read a few pages', color: 3);

    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          todayNowProvider.overrideWith(
            (ref) => Stream.value(DateTime(2026, 12, 7, 7, 30)),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          theme: ThemeData(useMaterial3: true),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: M3ETheme(
            data: M3EThemeData.light(),
            child: const TodayScreen(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    expect(find.text('Morning'), findsOneWidget);
    expect(find.text('Meditate deeply every morning'), findsOneWidget);
    expect(find.text('Stretch before bed'), findsOneWidget);
    // The unrouted section label is localized (Arabic "Any time").
    expect(find.text('في أي وقت'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('Habits tab overflow menu skips today and undo restores', (
    tester,
  ) async {
    final meditate = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);

    await pumpScreen(tester);
    // Re-pump as the Habits tab (HabitCard hosts the overflow Skip).
    await tester.pumpWidget(wrap(const HabitsScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final menuKey = ValueKey('habit-skip-menu-$meditate');
    expect(find.byKey(menuKey), findsOneWidget);
    await tester.tap(find.byKey(menuKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Skip today'), findsOneWidget);
    await tester.tap(find.text('Skip today'));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 300));

    expect((await habits.getSkips(meditate)).map((s) => s.date), [
      formatDate(DateTime.now()),
    ]);
    expect(find.text('Undo'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(await habits.getSkips(meditate), isEmpty);

    await cleanup(tester);
  });

  testWidgets('Habits tab checked-today habit exposes no Skip item', (
    tester,
  ) async {
    final meditate = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    await habits.checkIn(meditate, formatDate(DateTime.now()));

    await tester.pumpWidget(wrap(const HabitsScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester);

    expect(find.text('Meditate'), findsOneWidget);
    // Already checked in today: no overflow Skip is offered, so no skip
    // row can hide the completed check-in from Today's due list.
    expect(find.byKey(ValueKey('habit-skip-menu-$meditate')), findsNothing);
    expect(find.text('Skip today'), findsNothing);
    expect(await habits.getSkips(meditate), isEmpty);

    await cleanup(tester);
  });

  testWidgets('Habits tab already-skipped habit exposes no Skip item', (
    tester,
  ) async {
    final meditate = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    final today = formatDate(DateTime.now());
    await habits.skipHabitDay(meditate, today);

    await tester.pumpWidget(wrap(const HabitsScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester);

    expect(find.text('Meditate'), findsOneWidget);
    // Already skipped today: no second Skip (whose Undo would unskip the
    // original skip); the single original skip row is untouched.
    expect(find.byKey(ValueKey('habit-skip-menu-$meditate')), findsNothing);
    expect(find.text('Skip today'), findsNothing);
    expect((await habits.getSkips(meditate)).map((s) => s.date), [today]);

    await cleanup(tester);
  });

  test('computeTodayViewModel groups by routine (key 0 unrouted) and filters skipped', () async {
    final morning = await blockedRoutine('Morning', 6 * 60, 10 * 60);
    final meditate = await habits.create(name: 'Meditate', color: 1);
    await habits.setHabitRoutine(meditate, morning);
    final read = await habits.create(name: 'Read', color: 2);
    final stretch = await habits.create(name: 'Stretch', color: 3);
    await habits.setHabitRoutine(stretch, morning);

    final all = await habits.getAll();
    final now = DateTime.now();

    final vm = computeTodayViewModel(habits: all, checkins: const [], now: now);
    expect(vm.byRoutine.keys, containsAll(<int>[morning, 0]));
    expect(
      vm.byRoutine[morning]!.map((h) => h.habit.id),
      containsAll(<int>[meditate, stretch]),
    );
    expect(vm.byRoutine[0]!.map((h) => h.habit.id), [read]);
    // Flat list is unchanged: every due habit appears exactly once.
    expect(vm.habits.map((h) => h.habit.id), hasLength(3));

    final filtered = computeTodayViewModel(
      habits: all,
      checkins: const [],
      now: now,
      skippedHabitIds: {meditate},
    );
    expect(filtered.habits.map((h) => h.habit.id), isNot(contains(meditate)));
    expect(filtered.byRoutine[morning]!.map((h) => h.habit.id), [stretch]);
  });
}
