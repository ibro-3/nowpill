import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/features/habits/habit_providers.dart';
import 'package:nowpill/features/today/selected_day.dart';
import 'package:nowpill/features/today/today_screen.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = createTestDatabase();
  });

  tearDown(() async => db.close());

  test('a skipped elapsed day is streak-neutral (manual freeze)', () async {
    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    final habits = HabitRepository(db);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final id = await habits.create(
      name: 'Meditate',
      color: 0xFF2DD4A8,
      freezeMode: FreezeMode.manual,
      createdAt: today.subtract(const Duration(days: 9)),
    );
    // Eight completions ending two days ago; yesterday is skipped.
    for (var i = 2; i <= 9; i++) {
      await habits.checkIn(id, formatDate(today.subtract(Duration(days: i))));
    }
    final yesterday = formatDate(today.subtract(const Duration(days: 1)));
    await habits.skipDay(id, yesterday);

    // Stream providers settle asynchronously; listen (keeps the chain
    // subscribed) and pump the event queue until the value lands.
    final habit = (await habits.getById(id))!;
    final key = (
      start: habit.createdAt.toLocal(),
      habitUuid: habit.uuid,
      routineUuid: habit.routineUuid,
    );
    final neutralSub = container.listen(neutralDaysProvider(key), (_, _) {});
    addTearDown(neutralSub.close);
    final streakSub = container.listen(habitStreakProvider(id), (_, _) {});
    addTearDown(streakSub.close);
    final pausedSub = container.listen(pausedTodayHabitIdsProvider, (_, _) {});
    addTearDown(pausedSub.close);

    var neutral = const <String>{};
    for (var i = 0; i < 50 && !neutral.contains(yesterday); i++) {
      await pumpEventQueue();
      neutral = container.read(neutralDaysProvider(key));
    }
    expect(neutral, contains(yesterday));
    // Manual mode: an unskipped elapsed miss would reset the streak to 0.
    expect(container.read(habitStreakProvider(id)).currentStreak, 8);

    // Skipping today removes the habit from today's denominator.
    await habits.skipDay(id, formatDate(today));
    var pausedToday = const <int>{};
    for (var i = 0; i < 50 && !pausedToday.contains(id); i++) {
      await pumpEventQueue();
      pausedToday = container.read(pausedTodayHabitIdsProvider);
    }
    expect(pausedToday, contains(id));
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

  testWidgets('swiping left on a due row skips today; Undo restores', (
    tester,
  ) async {
    // Captured once: a run crossing midnight must not compare against a
    // different day than the one the UI acted on.
    final today = formatDate(DateTime.now());
    final habits = HabitRepository(db);
    final id = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);

    tester.view.physicalSize = const Size(420, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const TodayScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('0/1'), findsOneWidget);

    await tester.drag(
      find.byKey(Key('today-swipe-$id')),
      const Offset(-500, 0),
    );
    await settle(tester);
    await settle(tester);

    final skips = await habits.getSkips(id);
    expect(skips.map((s) => s.date), contains(today));

    // Excluded from today's progress (paused-today set).
    expect(find.text('0/0'), findsOneWidget);

    await tester.tap(find.text('Undo').first);
    await settle(tester);
    expect(await habits.getSkips(id), isEmpty);
    expect(find.text('0/1'), findsWidgets);
    await cleanup(tester);
  });

  testWidgets('skip is today-only: a past selected day offers no skip', (
    tester,
  ) async {
    final past = dateOnly(DateTime.now()).subtract(const Duration(days: 1));
    final habits = HabitRepository(db);
    final id = await habits.create(
      name: 'Meditate',
      color: 0xFF2DD4A8,
      createdAt: past.subtract(const Duration(days: 5)),
    );

    tester.view.physicalSize = const Size(420, 1100);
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

    // The habit still shows for the past day, but a left swipe must not
    // neutralize the miss: skip is a today-only action.
    expect(find.text('Meditate'), findsOneWidget);
    await tester.drag(
      find.byKey(Key('today-swipe-$id')),
      const Offset(-500, 0),
    );
    await settle(tester);
    await settle(tester);
    expect(
      await habits.getSkips(id),
      isEmpty,
      reason: 'a past day cannot be skipped',
    );
    await cleanup(tester);
  });
}

class _PinnedSelectedDay extends SelectedDayNotifier {
  _PinnedSelectedDay(this.day);

  final DateTime day;

  @override
  DateTime? build() => dateOnly(day);
}
