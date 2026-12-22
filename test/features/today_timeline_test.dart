import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/motion/spring_entrance.dart';
import 'package:nowpill/core/theme/app_identity.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/features/today/today_screen.dart';
import 'package:nowpill/features/today/today_view_model.dart';
import 'package:nowpill/features/today/widgets/day_timeline.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

Habit habit(int id, {String? name, int sortOrder = 0, DateTime? reminder}) =>
    Habit(
      id: id,
      uuid: 'uuid-$id',
      updatedAt: DateTime(2026, 1, 1),
      name: name ?? 'Habit $id',
      iconKey: 'spark',
      color: 0xFF2DD4A8,
      scheduleType: HabitScheduleType.daily,
      reminderTime: reminder,
      freezeMode: FreezeMode.auto,
      kind: HabitKind.build,
      goalMode: GoalMode.atLeast,
      timed: false,
      createdAt: DateTime(2026, 1, 1),
      sortOrder: sortOrder,
    );

/// Minutes since local midnight for a wall-clock time.
int minutes(int hour, [int minute = 0]) => hour * 60 + minute;

Widget wrap(Widget child) => ProviderScope(
  child: MaterialApp(
    localizationsDelegates: testLocalizationsDelegates,
    supportedLocales: testSupportedLocales,
    home: M3ETheme(data: M3EThemeData.light(), child: child),
  ),
);

void main() {
  group('buildTimeline', () {
    test('an 08:00 reminder lands in morning', () {
      final sections = buildTimeline([habit(1)], {1: minutes(8)});
      expect(sections.single.part, DayPart.morning);
      expect(sections.single.habits.map((h) => h.id), [1]);
    });

    test('a 15:00 reminder lands in afternoon', () {
      final sections = buildTimeline([habit(1)], {1: minutes(15)});
      expect(sections.single.part, DayPart.afternoon);
    });

    test('a 21:00 reminder lands in evening', () {
      final sections = buildTimeline([habit(1)], {1: minutes(21)});
      expect(sections.single.part, DayPart.evening);
    });

    test('no reminder lands in anytime', () {
      final sections = buildTimeline([habit(1)], {1: null});
      expect(sections.single.part, DayPart.anytime);
    });

    test('sections stay in morning, afternoon, evening, anytime order', () {
      final sections = buildTimeline(
        [habit(1), habit(2), habit(3), habit(4)],
        {1: null, 2: minutes(21), 3: minutes(8), 4: minutes(15)},
      );
      expect(sections.map((s) => s.part), [
        DayPart.morning,
        DayPart.afternoon,
        DayPart.evening,
        DayPart.anytime,
      ]);
      expect(sections.map((s) => s.habits.single.id), [3, 4, 2, 1]);
    });

    test('sorts a section by reminder time, then habit order', () {
      final sections = buildTimeline(
        [
          habit(1, sortOrder: 2),
          habit(2, sortOrder: 0),
          habit(3, sortOrder: 1),
        ],
        {1: minutes(9), 2: minutes(8), 3: minutes(8)},
      );
      expect(sections.single.habits.map((h) => h.id), [2, 3, 1]);
    });

    test('omits empty parts', () {
      final sections = buildTimeline([habit(1)], {1: minutes(15)});
      expect(sections.map((s) => s.part), [DayPart.afternoon]);
    });

    test('an empty due list yields no sections', () {
      expect(buildTimeline([], {}), isEmpty);
    });
  });

  group('reminder minutes in the view model', () {
    test('a TodayHabit exposes its reminder as local minutes', () {
      final item = TodayHabit(
        habit: habit(1, reminder: DateTime(2026, 1, 1, 8, 30)),
        checkedToday: false,
      );
      expect(item.reminderMinutes, minutes(8, 30));
    });

    test('a TodayHabit without a reminder exposes null', () {
      final item = TodayHabit(habit: habit(1), checkedToday: false);
      expect(item.reminderMinutes, isNull);
    });

    test('the view model maps reminder minutes by habit id', () {
      final vm = TodayViewModel(
        habits: [
          TodayHabit(
            habit: habit(1, reminder: DateTime(2026, 1, 1, 8)),
            checkedToday: false,
          ),
          TodayHabit(habit: habit(2), checkedToday: false),
        ],
      );
      expect(vm.reminderMinutes, {1: minutes(8), 2: null});
    });
  });

  group('DayTimeline', () {
    testWidgets('renders one SectionHeader per non-empty part', (tester) async {
      await tester.pumpWidget(
        wrap(
          DayTimeline(
            sections: [
              TimelineSection(part: DayPart.morning, habits: [habit(1)]),
              TimelineSection(part: DayPart.anytime, habits: [habit(2)]),
            ],
            onCheck: (_) {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Morning'), findsOneWidget);
      expect(find.text('Anytime'), findsOneWidget);
      expect(find.text('Afternoon'), findsNothing);
      expect(find.text('Evening'), findsNothing);
    });

    testWidgets('checking a row forwards the habit', (tester) async {
      Habit? checked;
      await tester.pumpWidget(
        wrap(
          DayTimeline(
            sections: [
              TimelineSection(part: DayPart.morning, habits: [habit(1)]),
            ],
            onCheck: (h) => checked = h,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.bySemanticsLabel('Check in Habit 1'));
      expect(checked?.id, 1);
    });

    testWidgets('staggers sections with the house 60ms/180ms values', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrap(
          DayTimeline(
            sections: [
              TimelineSection(part: DayPart.morning, habits: [habit(1)]),
              TimelineSection(part: DayPart.afternoon, habits: [habit(2)]),
            ],
            onCheck: (_) {},
          ),
        ),
      );

      final entrances = tester
          .widgetList<SpringEntrance>(find.byType(SpringEntrance))
          .toList();
      expect(entrances, hasLength(2));
      expect(entrances.map((e) => e.index), [0, 1]);
      for (final entrance in entrances) {
        expect(entrance.staggerStep, const Duration(milliseconds: 60));
        expect(entrance.maxStagger, const Duration(milliseconds: 180));
      }
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('does not overflow at 320dp with 2x text', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        wrap(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 800),
              textScaler: TextScaler.linear(2),
            ),
            child: SingleChildScrollView(
              child: DayTimeline(
                sections: [
                  TimelineSection(
                    part: DayPart.morning,
                    habits: [
                      habit(
                        1,
                        name:
                            'A very long habit name that keeps going and going',
                        reminder: DateTime(2026, 1, 1, 8),
                      ),
                    ],
                  ),
                  TimelineSection(
                    part: DayPart.evening,
                    habits: [
                      habit(
                        2,
                        name: 'Another extremely long habit name for wrapping',
                        reminder: DateTime(2026, 1, 1, 21),
                      ),
                    ],
                  ),
                ],
                onCheck: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.takeException(), isNull);
    });
  });

  group('Today screen timeline', () {
    late AppDatabase db;

    setUp(() {
      db = createTestDatabase();
    });

    Widget screen() => ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: wrap(const TodayScreen()),
    );

    testWidgets('a done habit collapses out of its day-part section', (
      tester,
    ) async {
      final habits = HabitRepository(db);
      final now = DateTime.now();
      final id = await habits.create(
        name: 'Morning habit',
        color: 0xFF2DD4A8,
        reminderTime: DateTime(now.year, now.month, now.day, 8),
      );

      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(screen());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Morning'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byKey(ValueKey('today-habit-$id')),
          matching: find.bySemanticsLabel('Check in Morning habit'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // The timeline drops the finished habit (its part is now empty)…
      expect(find.text('Morning'), findsNothing);
      // …but the done-today list below keeps it for undo and mood.
      expect(find.byKey(ValueKey('today-habit-$id')), findsOneWidget);
      expect(
        find.bySemanticsLabel('Undo check-in for Morning habit'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await db.close();
    });
  });
}
