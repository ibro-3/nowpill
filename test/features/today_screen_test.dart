import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/format/app_format.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/data/repositories/task_repository.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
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

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const TodayScreen()));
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

  testWidgets('sections render overdue, habits, and due-today', (tester) async {
    final tasks = TaskRepository(db);
    final habits = HabitRepository(db);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    await tasks.create(
      title: 'Pay rent',
      dueAt: today.subtract(const Duration(days: 2)),
    );
    await tasks.create(title: 'Buy groceries', dueAt: today);
    await habits.create(name: 'Meditate', color: 0xFF2DD4A8);

    await pumpScreen(tester);

    expect(find.text('Overdue'), findsOneWidget);
    expect(find.text('Habits'), findsOneWidget);
    expect(find.text('Due today'), findsOneWidget);
    expect(find.text('Pay rent'), findsOneWidget);
    expect(find.text('Buy groceries'), findsOneWidget);
    expect(find.text('Meditate'), findsOneWidget);
    expect(find.text('0/3'), findsOneWidget);
    expect(find.text('3 to go · 0 done'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('mixed completion updates ring then celebrates', (tester) async {
    final tasks = TaskRepository(db);
    final habits = HabitRepository(db);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final taskId = await tasks.create(title: 'Buy groceries', dueAt: today);
    final habitId = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);

    await pumpScreen(tester);
    expect(find.text('0/2'), findsOneWidget);
    expect(find.text('All done for today!'), findsNothing);

    // Complete the task.
    await tester.tap(find.bySemanticsLabel('Mark complete'));
    await settle(tester);
    expect(find.text('1/2'), findsOneWidget);
    expect(find.text('Done today'), findsOneWidget);
    expect(find.text('All done for today!'), findsNothing);

    // Check in the habit -> all done, celebration fires.
    await tester.tap(find.bySemanticsLabel('Check in Meditate'));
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

    // Undo the habit check-in -> celebration stops.
    await tester.tap(find.bySemanticsLabel('Undo check-in for Meditate'));
    await settle(tester);
    expect(find.text('1/2'), findsOneWidget);
    expect(find.text('All done for today!'), findsNothing);

    // Reopen the task from the Done section.
    await tester.tap(find.bySemanticsLabel('Mark incomplete'));
    await settle(tester);
    expect(find.text('0/2'), findsOneWidget);
    expect(find.text('Done today'), findsNothing);

    final checkins = await habits.getCheckins(habitId);
    expect(checkins, isEmpty);
    final task = await tasks.getById(taskId);
    expect(task!.completedAt, isNull);
    await cleanup(tester);
  });

  testWidgets('overdue task stays until completed', (tester) async {
    final tasks = TaskRepository(db);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await tasks.create(
      title: 'Pay rent',
      dueAt: today.subtract(const Duration(days: 2)),
    );

    await pumpScreen(tester);
    expect(find.text('Overdue'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Mark complete'));
    await settle(tester);

    expect(find.text('Overdue'), findsNothing);
    expect(find.text('Done today'), findsOneWidget);
    expect(find.text('All done for today!'), findsOneWidget);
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
    expect(find.text('Journal'), findsOneWidget);
    expect(find.text('Sauna'), findsNothing);
    await cleanup(tester);
  });

  testWidgets('a seventh check-in celebrates a streak milestone', (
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
    expect(find.text('7-day streak!'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Check in Meditate'));
    await settle(tester);
    await settle(tester);
    expect(find.text('7-day streak!'), findsOneWidget);

    // The milestone is one-shot: a later check-in does not repeat the banner.
    await tester.tap(find.bySemanticsLabel('Undo check-in for Meditate'));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Check in Meditate'));
    await settle(tester);
    expect(find.text('7-day streak!'), findsNothing);
    await cleanup(tester);
  });

  testWidgets('FAB menu creates a task prefilled with today', (tester) async {
    await pumpScreen(tester);
    expect(find.byType(FloatingPills), findsOneWidget);
    expect(find.byType(M3ETextField), findsNothing);

    await tester.tap(find.byType(M3EFabMenu));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('New habit'), findsOneWidget);
    // New note is no longer a Today FAB action (notes live on the Chat tab).
    expect(find.text('New note'), findsNothing);

    await tester.tap(find.text('New task'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Add task'), findsOneWidget);
    // Today's date is prefilled rather than the "Set date" placeholder.
    expect(find.text(formatDate(DateTime.now())), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('FAB menu has no New note action', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byType(M3EFabMenu));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('New note'), findsNothing);
    // Notes are created from the Chat tab / /chat?compose=1, not this FAB.
    expect(find.text('Write a note…'), findsNothing);
    await cleanup(tester);
  });

  testWidgets('rail-width dashboard uses the same FAB menu', (tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(const TodayScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(M3EFabMenu), findsOneWidget);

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

  testWidgets('habit check-in records against the selected day', (
    tester,
  ) async {
    final habits = HabitRepository(db);
    final habitId = await habits.create(name: 'Meditate', color: 0xFF2DD4A8);
    final past = DateTime(2026, 11, 29);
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

    await tester.ensureVisible(find.bySemanticsLabel('Check in Meditate'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Check in Meditate'));
    await settle(tester);

    final checkins = await habits.getCheckins(habitId);
    expect(checkins.map((c) => c.date), contains(formatDate(past)));
    expect(
      checkins.map((c) => c.date),
      isNot(contains(formatDate(DateTime.now()))),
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
