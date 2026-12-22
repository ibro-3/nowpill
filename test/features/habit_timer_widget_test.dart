import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/data/timers/timer_alerts.dart';
import 'package:nowpill/domain/habit_timer_state.dart';
import 'package:nowpill/features/habits/widgets/habit_timer_sheet.dart';
import 'package:nowpill/features/runner/widgets/habit_timer_card.dart';
import 'package:nowpill/features/today/today_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';
import '../helpers/test_localizations.dart';

/// Records alert calls instead of touching the notification plugin.
class FakeTimerAlerts implements TimerAlerts {
  final List<int> canceled = [];

  @override
  Future<void> showRunning(HabitTimerState state, String habitName) async {}

  @override
  Future<void> scheduleTargetAlarm(
    HabitTimerState state,
    String habitName,
  ) async {}

  @override
  Future<void> cancel(int habitId) async {
    canceled.add(habitId);
  }
}

void main() {
  late SemanticsHandle semanticsHandle;

  Future<void> pumpCard(WidgetTester tester) async {
    semanticsHandle = tester.ensureSemantics();
    // Expanded width so all three mode segments are visible (the group
    // scrolls on compact widths).
    tester.view.physicalSize = const Size(800, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(
          data: M3EThemeData.light(),
          child: const Scaffold(
            body: SingleChildScrollView(child: HabitTimerCard()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('counts down while running and holds while paused', (
    tester,
  ) async {
    await pumpCard(tester);
    await tester.tap(find.text('Focus timer').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('10:00'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Start timer'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('09:58'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Pause timer'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('09:58'), findsOneWidget);
    semanticsHandle.dispose();
  });

  testWidgets('pomodoro mode shows the focus phase', (tester) async {
    await pumpCard(tester);
    await tester.tap(find.text('Focus timer').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('Pomodoro').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Focus'), findsOneWidget);
    expect(find.text('25:00'), findsOneWidget);
    semanticsHandle.dispose();
  });

  // The timed habit sheet: a persisted focus session driven by an injected
  // clock, opened from the Today tile's affordance.
  group('habit timer sheet', () {
    late AppDatabase db;
    late HabitRepository habits;
    late FakeTimerAlerts alerts;
    late DateTime now;

    DateTime clock() => now;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = createTestDatabase();
      habits = HabitRepository(db);
      alerts = FakeTimerAlerts();
      now = DateTime(2026, 12, 22, 9);
    });

    tearDown(() async {
      await db.close();
    });

    Widget wrap(Widget child, {double textScale = 1}) {
      return ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          timerAlertsProvider.overrideWithValue(alerts),
        ],
        child: M3ETheme(
          data: M3EThemeData.light(),
          child: MaterialApp(
            theme: ThemeData(useMaterial3: true),
            localizationsDelegates: testLocalizationsDelegates,
            supportedLocales: testSupportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: child,
          ),
        ),
      );
    }

    Future<Habit> timedHabit({double target = 10}) async {
      final id = await habits.create(
        name: 'Focus',
        color: 0xFF2DD4A8,
        targetAmount: target,
        timed: true,
      );
      return (await habits.getById(id))!;
    }

    Future<void> pumpToday(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(wrap(TodayScreen(clock: clock)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    /// The sheet's one-second ticker never settles, so step fixed frames.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> openSheet(
      WidgetTester tester,
      Habit habit, {
      double textScale = 1,
      Size size = const Size(420, 900),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: Center(
              child: Builder(
                builder: (context) => M3EButton(
                  key: const ValueKey('open-timer-sheet'),
                  onPressed: () =>
                      showHabitTimerSheet(context, habit: habit, clock: clock),
                  label: const Text('open timer'),
                ),
              ),
            ),
          ),
          textScale: textScale,
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('open-timer-sheet')));
      await settle(tester);
    }

    Future<void> cleanup(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      // Drift schedules zero-duration timers when the container tears its
      // stream queries down; run them before the test's timer check.
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('a timed habit offers the timer on Today and opens the sheet', (
      tester,
    ) async {
      final habit = await timedHabit();
      await pumpToday(tester);

      final affordance = find.byKey(ValueKey('habit-timer-${habit.id}'));
      expect(affordance, findsOneWidget);

      await tester.tap(affordance);
      await settle(tester);

      expect(find.byType(HabitTimerSheet), findsOneWidget);
      expect(find.text('10:00'), findsOneWidget);
      await cleanup(tester);
    });

    testWidgets('a non-timed habit has no timer affordance', (tester) async {
      final id = await habits.create(
        name: 'Water',
        color: 0xFF00B4D8,
        targetAmount: 8,
      );
      await pumpToday(tester);

      expect(find.byKey(ValueKey('habit-timer-$id')), findsNothing);
      await cleanup(tester);
    });

    testWidgets('the sheet counts down and pause flips to resume', (
      tester,
    ) async {
      final habit = await timedHabit();
      await openSheet(tester, habit);

      // No session yet: the full goal and a start action.
      expect(find.text('10:00'), findsOneWidget);
      await tester.tap(find.text('Start timer'));
      await settle(tester);
      expect(find.byIcon(M3EIcons.pause), findsOneWidget);

      now = now.add(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('09:58'), findsOneWidget);

      await tester.tap(find.byIcon(M3EIcons.pause));
      await settle(tester);
      expect(find.byIcon(M3EIcons.play_arrow), findsOneWidget);

      // Paused time does not count down.
      now = now.add(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('09:58'), findsOneWidget);
      await cleanup(tester);
    });

    testWidgets('reaching the target logs the check-in and closes', (
      tester,
    ) async {
      final habit = await timedHabit(target: 1);
      await openSheet(tester, habit);
      await tester.tap(find.text('Start timer'));
      await settle(tester);

      now = now.add(const Duration(minutes: 1));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);

      expect(find.byType(HabitTimerSheet), findsNothing);
      final rows = await habits.getCheckins(habit.id);
      expect(rows, hasLength(1));
      expect(rows.single.amount, 1);
      expect(alerts.canceled, contains(habit.id));
      await cleanup(tester);
    });

    testWidgets('a tick long past the target caps at the target', (
      tester,
    ) async {
      final habit = await timedHabit(target: 1);
      await openSheet(tester, habit);
      await tester.tap(find.text('Start timer'));
      await settle(tester);

      // Device sleep: the ticker fires hours after the target.
      now = now.add(const Duration(hours: 2));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);

      expect(find.byType(HabitTimerSheet), findsNothing);
      final rows = await habits.getCheckins(habit.id);
      expect(rows, hasLength(1));
      expect(rows.single.amount, 1);
      await cleanup(tester);
    });

    testWidgets('finishing early asks first; cancel keeps it running', (
      tester,
    ) async {
      final habit = await timedHabit();
      await openSheet(tester, habit);
      await tester.tap(find.text('Start timer'));
      await settle(tester);

      now = now.add(const Duration(minutes: 3));
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(find.byKey(const ValueKey('timer-finish')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Finish early?'), findsOneWidget);
      expect(find.text('Log 3 minutes?'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('timer-cancel')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(HabitTimerSheet), findsOneWidget);
      expect(find.byIcon(M3EIcons.pause), findsOneWidget);
      expect(await habits.getCheckins(habit.id), isEmpty);

      await tester.tap(find.byKey(const ValueKey('timer-finish')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const ValueKey('timer-confirm')));
      await tester.pump();
      await settle(tester);

      expect(find.byType(HabitTimerSheet), findsNothing);
      final rows = await habits.getCheckins(habit.id);
      expect(rows.single.amount, 3);
      await cleanup(tester);
    });

    testWidgets('the ticker does not pop the early-finish question', (
      tester,
    ) async {
      final habit = await timedHabit(target: 1);
      await openSheet(tester, habit);
      await tester.tap(find.text('Start timer'));
      await settle(tester);

      now = now.add(const Duration(seconds: 30));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byKey(const ValueKey('timer-finish')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Finish early?'), findsOneWidget);

      // The target passes while the question is open: the ticker must not
      // finish underneath it (that would pop the dialog and wedge _busy with
      // the sheet still open).
      now = now.add(const Duration(minutes: 2));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('Finish early?'), findsOneWidget);
      expect(find.byType(HabitTimerSheet), findsOneWidget);

      // Cancelling hands control back: the next tick sees the target and
      // finishes for real, exactly once.
      await tester.tap(find.byKey(const ValueKey('timer-cancel')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);

      expect(find.byType(HabitTimerSheet), findsNothing);
      expect(await habits.getCheckins(habit.id), hasLength(1));
      await cleanup(tester);
    });

    testWidgets('320dp at 2x text does not overflow', (tester) async {
      final habit = await timedHabit();
      await openSheet(tester, habit, textScale: 2, size: const Size(320, 640));
      await tester.tap(find.text('Start timer'));
      await settle(tester);

      expect(find.byType(HabitTimerSheet), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cleanup(tester);
    });
  });
}
