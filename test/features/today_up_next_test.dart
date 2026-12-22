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
import 'package:nowpill/features/today/selected_day.dart';
import 'package:nowpill/features/today/today_providers.dart';
import 'package:nowpill/features/today/today_screen.dart';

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
    tester.view.physicalSize = const Size(420, 1100);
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

  Finder upNextCard() => find.byKey(const Key('up-next-card'));

  Finder upNextDescendant(Finder matching) =>
      find.descendant(of: upNextCard(), matching: matching);

  testWidgets('Up Next card names the first unchecked habit', (tester) async {
    final habits = HabitRepository(db);
    await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    await habits.create(name: 'Read', color: 0xFF5B8DEF);

    await pumpScreen(tester);

    expect(upNextCard(), findsOneWidget);
    expect(upNextDescendant(find.text('Up next')), findsOneWidget);
    expect(upNextDescendant(find.text('Meditate')), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('checking the Up Next habit advances the card', (tester) async {
    final habits = HabitRepository(db);
    await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    await habits.create(name: 'Read', color: 0xFF5B8DEF);

    await pumpScreen(tester);
    await tester.tap(
      upNextDescendant(find.bySemanticsLabel('Check in Meditate')),
    );
    await settle(tester);

    expect(upNextDescendant(find.text('Read')), findsOneWidget);
    expect(upNextDescendant(find.text('Meditate')), findsNothing);
    await cleanup(tester);
  });

  testWidgets('Up Next card hides when everything is done', (tester) async {
    final habits = HabitRepository(db);
    final id = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    await habits.checkIn(id, formatDate(DateTime.now()));

    await pumpScreen(tester);

    expect(upNextCard(), findsNothing);
    await cleanup(tester);
  });

  testWidgets('Up Next card hides on a past selected day', (tester) async {
    final habits = HabitRepository(db);
    await habits.create(name: 'Meditate', color: 0xFF2DD4A8);

    await pumpScreen(
      tester,
      overrides: [
        selectedDayProvider.overrideWith(
          () => _PinnedSelectedDay(
            DateTime.now().subtract(const Duration(days: 1)),
          ),
        ),
      ],
    );

    expect(upNextCard(), findsNothing);
    // The tile itself still renders for backfill on that day.
    expect(find.text('Meditate'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('a reminder that just passed wins Up Next over manual order', (
    tester,
  ) async {
    final habits = HabitRepository(db);
    await habits.create(
      name: 'Read',
      color: 0xFF5B8DEF,
      createdAt: DateTime(2026, 1, 1),
      sortOrder: 0,
    );
    await habits.create(
      name: 'Meditate',
      color: 0xFF2DD4A8,
      createdAt: DateTime(2026, 1, 1),
      reminderTime: DateTime(2026, 1, 5, 9, 55),
      sortOrder: 1,
    );

    await pumpScreen(
      tester,
      overrides: [
        // nowProvider is midnight-cached by design: pin it early to prove the
        // ranking reads the live clock, not the app-start time.
        nowProvider.overrideWithValue(DateTime(2026, 1, 5, 8)),
        upNextClockProvider.overrideWithValue(() => DateTime(2026, 1, 5, 10)),
      ],
    );

    expect(upNextDescendant(find.text('Meditate')), findsOneWidget);
    expect(upNextDescendant(find.text('Read')), findsNothing);
    await cleanup(tester);
  });

  testWidgets('a stacked child leads once its anchor is checked', (
    tester,
  ) async {
    final habits = HabitRepository(db);
    final anchorId = await habits.create(
      name: 'Meditate',
      color: 0xFF2DD4A8,
      createdAt: DateTime(2026, 1, 1),
      sortOrder: 0,
    );
    final anchor = await habits.getById(anchorId);
    await habits.create(
      name: 'Stretch',
      color: 0xFFFF6B5E,
      createdAt: DateTime(2026, 1, 1),
      sortOrder: 1,
    );
    await habits.create(
      name: 'Read',
      color: 0xFF5B8DEF,
      createdAt: DateTime(2026, 1, 1),
      sortOrder: 2,
      stackedAfterUuid: anchor!.uuid,
    );
    await habits.checkIn(anchorId, '2026-01-05');

    await pumpScreen(
      tester,
      overrides: [nowProvider.overrideWithValue(DateTime(2026, 1, 5, 10))],
    );

    expect(upNextDescendant(find.text('Read')), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('Up Next offers the runner for a routine with 2+ to do', (
    tester,
  ) async {
    final habits = HabitRepository(db);
    final routineId = await habits.createRoutine('Morning', 0xFF2DD4A8);
    final meditate = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    final read = await habits.create(name: 'Read', color: 0xFF5B8DEF);
    await habits.setHabitRoutine(meditate, routineId);
    await habits.setHabitRoutine(read, routineId);

    await pumpScreen(tester);

    expect(upNextDescendant(find.text('Run routine')), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('long-pressing a checked tile records a mood', (tester) async {
    final habits = HabitRepository(db);
    final id = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    await habits.checkIn(id, formatDate(DateTime.now()));

    await pumpScreen(tester);
    await tester.longPress(find.byKey(Key('today-habit-$id')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('How did it feel?'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Good'));
    await settle(tester);

    expect((await habits.getCheckins(id)).single.mood, 4);
    await cleanup(tester);
  });

  testWidgets('clearing the mood from the sheet resets it to null', (
    tester,
  ) async {
    final habits = HabitRepository(db);
    final id = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    final today = formatDate(DateTime.now());
    await habits.checkIn(id, today);
    await habits.setCheckinMood(id, today, 3);

    await pumpScreen(tester);
    await tester.longPress(find.byKey(Key('today-habit-$id')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Clear mood'));
    await settle(tester);

    expect((await habits.getCheckins(id)).single.mood, isNull);
    await cleanup(tester);
  });

  testWidgets('swiping a due row checks the habit in', (tester) async {
    final habits = HabitRepository(db);
    final id = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);

    await pumpScreen(tester);
    await tester.drag(find.byKey(Key('today-swipe-$id')), const Offset(500, 0));
    await settle(tester);
    await settle(tester);

    final checkins = await habits.getCheckins(id);
    expect(checkins.map((c) => c.date), contains(formatDate(DateTime.now())));
    await cleanup(tester);
  });

  testWidgets('a short swipe springs back without checking in', (tester) async {
    final habits = HabitRepository(db);
    final id = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);

    await pumpScreen(tester);
    await tester.drag(find.byKey(Key('today-swipe-$id')), const Offset(60, 0));
    await settle(tester);
    await settle(tester);

    expect(await habits.getCheckins(id), isEmpty);
    await cleanup(tester);
  });

  testWidgets('swiping a measurable row completes its goal', (tester) async {
    final habits = HabitRepository(db);
    final id = await habits.create(
      name: 'Water',
      color: 0xFF5B8DEF,
      targetAmount: 3,
    );
    await habits.checkIn(id, formatDate(DateTime.now()), amount: 1);

    await pumpScreen(tester);
    await tester.drag(find.byKey(Key('today-swipe-$id')), const Offset(500, 0));
    await settle(tester);
    await settle(tester);

    final checkins = await habits.getCheckins(id);
    expect(checkins, hasLength(1));
    expect(checkins.single.amount, 3);
    await cleanup(tester);
  });
}

class _PinnedSelectedDay extends SelectedDayNotifier {
  _PinnedSelectedDay(this.day);

  final DateTime day;

  @override
  DateTime? build() => dateOnly(day);
}
