import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/time/now_provider.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/features/habits/widgets/habit_week_strip.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

void main() {
  late AppDatabase db;

  // Wednesday 2026-12-16. Monday-start week: 14 … 20.
  final today = DateTime(2026, 12, 16, 9, 30);

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'settings.weekStartsOnMonday': true,
    });
    db = createTestDatabase();
  });

  Widget wrap(Widget child, {TextDirection direction = TextDirection.ltr}) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        nowProvider.overrideWithValue(today),
      ],
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: Directionality(
            textDirection: direction,
            child: Scaffold(body: child),
          ),
        ),
      ),
    );
  }

  Future<void> pumpStrip(
    WidgetTester tester, {
    required Habit habit,
    VoidCallback? onToggleToday,
    ValueChanged<DateTime>? onSelectDay,
    Size size = const Size(420, 400),
    double textScale = 1,
    TextDirection direction = TextDirection.ltr,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      wrap(
        HabitWeekStrip(
          habit: habit,
          onToggleToday: onToggleToday,
          onSelectDay: onSelectDay,
        ),
        direction: direction,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  }

  Future<Habit> makeHabit({
    String name = 'Read',
    HabitScheduleType scheduleType = HabitScheduleType.daily,
    List<int>? weekdays,
    double? targetAmount,
  }) async {
    final repo = HabitRepository(db);
    final id = await repo.create(
      name: name,
      color: 0xFF2DD4A8,
      scheduleType: scheduleType,
      weekdays: weekdays,
      targetAmount: targetAmount,
      createdAt: DateTime(2026, 1, 1),
    );
    return (await repo.getById(id))!;
  }

  Finder cell(DateTime day) =>
      find.byKey(ValueKey('week-day-${formatDate(day)}'));

  Finder fill(DateTime day) =>
      find.byKey(ValueKey('week-day-fill-${formatDate(day)}'));

  ({Radius start, Radius end}) radiusOf(WidgetTester tester, DateTime day) {
    final container = tester.widget<Container>(fill(day));
    final decoration = container.decoration! as BoxDecoration;
    final radius = decoration.borderRadius! as BorderRadiusDirectional;
    return (start: radius.topStart, end: radius.topEnd);
  }

  testWidgets('renders the seven days of the week from the locale week start', (
    tester,
  ) async {
    final habit = await makeHabit();
    await pumpStrip(tester, habit: habit);

    for (var i = 0; i < 7; i++) {
      expect(cell(DateTime(2026, 12, 14 + i)), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('week-day-2026-12-13')), findsNothing);
    await cleanup(tester);
  });

  testWidgets('announces each day with weekday, date and state', (
    tester,
  ) async {
    final habit = await makeHabit();
    await HabitRepository(db).checkIn(habit.id, '2026-12-14');
    final semantics = tester.ensureSemantics();
    await pumpStrip(tester, habit: habit);

    expect(find.bySemanticsLabel('Mon, Dec 14: Done'), findsOneWidget);
    expect(find.bySemanticsLabel('Tue, Dec 15: Missed'), findsOneWidget);
    expect(find.bySemanticsLabel('Wed, Dec 16: Not done yet'), findsOneWidget);
    expect(find.bySemanticsLabel('Thu, Dec 17: Future day'), findsOneWidget);

    semantics.dispose();
    await cleanup(tester);
  });

  testWidgets('tapping today toggles it', (tester) async {
    var toggles = 0;
    final habit = await makeHabit();
    await pumpStrip(tester, habit: habit, onToggleToday: () => toggles++);

    await tester.tap(cell(today));
    await tester.pump();
    expect(toggles, 1);
    await cleanup(tester);
  });

  testWidgets('tapping a past day backfills that date', (tester) async {
    DateTime? picked;
    final habit = await makeHabit();
    await pumpStrip(tester, habit: habit, onSelectDay: (day) => picked = day);

    await tester.tap(cell(DateTime(2026, 12, 14)));
    await tester.pump();
    expect(picked, DateTime(2026, 12, 14));
    await cleanup(tester);
  });

  testWidgets('future days are inert, off-schedule past days stay editable', (
    tester,
  ) async {
    var toggles = 0;
    DateTime? picked;
    final habit = await makeHabit(
      scheduleType: HabitScheduleType.weekdays,
      weekdays: [1],
    );
    await pumpStrip(
      tester,
      habit: habit,
      onToggleToday: () => toggles++,
      onSelectDay: (day) => picked = day,
    );

    await tester.tap(cell(DateTime(2026, 12, 17))); // future
    await tester.pump();
    expect(toggles, 0);
    expect(picked, isNull);

    // The heatmap lets any past day in range be backfilled; so does the strip.
    await tester.tap(cell(DateTime(2026, 12, 15))); // past, not scheduled
    await tester.pump();
    expect(picked, DateTime(2026, 12, 15));
    await cleanup(tester);
  });

  testWidgets('each day keeps a 48dp target, even at a narrow width', (
    tester,
  ) async {
    final habit = await makeHabit();
    await pumpStrip(tester, habit: habit, size: const Size(320, 400));

    for (var i = 0; i < 7; i++) {
      final size = tester.getSize(cell(DateTime(2026, 12, 14 + i)));
      expect(size.width, greaterThanOrEqualTo(48), reason: 'day $i width');
      expect(size.height, greaterThanOrEqualTo(48), reason: 'day $i height');
    }
    await cleanup(tester);
  });

  testWidgets('adjacent logged days merge into one run', (tester) async {
    final habit = await makeHabit();
    final repo = HabitRepository(db);
    for (final date in ['2026-12-14', '2026-12-15', '2026-12-16']) {
      await repo.checkIn(habit.id, date);
    }
    await pumpStrip(tester, habit: habit);

    final monday = radiusOf(tester, DateTime(2026, 12, 14));
    expect(monday.start, const Radius.circular(16));
    expect(monday.end, Radius.zero);

    final tuesday = radiusOf(tester, DateTime(2026, 12, 15));
    expect(tuesday.start, Radius.zero);
    expect(tuesday.end, Radius.zero);

    final wednesday = radiusOf(tester, DateTime(2026, 12, 16));
    expect(wednesday.start, Radius.zero);
    expect(wednesday.end, const Radius.circular(16));

    // A day outside the run stays a full pill.
    final thursday = radiusOf(tester, DateTime(2026, 12, 17));
    expect(thursday.start, const Radius.circular(16));
    expect(thursday.end, const Radius.circular(16));
    await cleanup(tester);
  });

  testWidgets('mirrors in RTL: the week starts on the right', (tester) async {
    final habit = await makeHabit();
    await pumpStrip(tester, habit: habit, direction: TextDirection.rtl);

    final monday = tester.getCenter(cell(DateTime(2026, 12, 14)));
    final sunday = tester.getCenter(cell(DateTime(2026, 12, 20)));
    expect(monday.dx, greaterThan(sunday.dx));
    await cleanup(tester);
  });

  testWidgets('survives 2x text without overflow', (tester) async {
    final habit = await makeHabit();
    await pumpStrip(tester, habit: habit, textScale: 2);

    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('the day mark springs its fill instead of snapping', (
    tester,
  ) async {
    const fillColor = Color(0xFF2DD4A8);

    Widget mark(bool filled) => M3ETheme(
      data: M3EThemeData.light(),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: WeekStripDayMark(
            key: const ValueKey('mark'),
            fillKey: const ValueKey('mark-fill'),
            filled: filled,
            fill: filled ? fillColor : null,
            text: '14',
            textStyle: const TextStyle(fontSize: 11),
            borderRadius: const BorderRadiusDirectional.all(
              Radius.circular(16),
            ),
          ),
        ),
      ),
    );

    Color? fillNow() {
      final container = tester.widget<Container>(
        find.byKey(const ValueKey('mark-fill')),
      );
      return (container.decoration! as BoxDecoration).color;
    }

    await tester.pumpWidget(mark(false));
    await tester.pumpWidget(mark(true));
    await tester.pump(const Duration(milliseconds: 16));

    final mid = fillNow();
    expect(mid, isNotNull);
    expect(mid!.a, greaterThan(0));
    expect(mid.a, lessThan(1), reason: 'still mid-spring');

    await tester.pump(const Duration(seconds: 2));
    expect(fillNow()!.a, 1, reason: 'settled on the full fill');
  });
}
