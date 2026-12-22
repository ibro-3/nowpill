import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/notifications/notification_action_handler.dart';
import 'package:nowpill/data/notifications/reminder_coordinator.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/timers/timer_session_store.dart';
import 'package:nowpill/domain/date_utils.dart';
import 'package:nowpill/domain/habit_schedule.dart';
import 'package:nowpill/domain/habit_timer_state.dart';
import 'package:nowpill/domain/reminder_planner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_database.dart';

/// Notification actions (Phase 22): payload round-trip, planner payloads, and
/// the resume stream-refresh that surfaces background-isolate writes.
void main() {
  group('parseReminderPayload', () {
    test('habit payload round-trips id, day, and label', () {
      final planned = planHabitReminders(
        habitName: 'Read',
        schedule: const HabitSchedule.daily(),
        reminderTime: DateTime(2026, 11, 23, 21),
        now: DateTime(2026, 11, 23, 8),
        checkedDays: const {},
        habitId: 7,
      );
      expect(planned, isNotEmpty);
      final parsed = parseReminderPayload(planned.first.payload);
      expect(parsed, isNotNull);
      expect(parsed!.kind, 'habit');
      expect(parsed.id, 7);
      expect(parsed.dayKey, formatDate(DateTime(2026, 11, 23)));
      expect(parsed.label, 'Read');
    });

    test('label containing colons survives', () {
      final planned = planHabitReminders(
        habitName: 'Review: PR 5',
        schedule: const HabitSchedule.daily(),
        reminderTime: DateTime(2026, 11, 23, 15),
        now: DateTime(2026, 11, 23, 8),
        checkedDays: const {},
        habitId: 1,
      );
      expect(
        parseReminderPayload(planned.first.payload)!.label,
        'Review: PR 5',
      );
    });

    test('invalid payloads return null', () {
      expect(parseReminderPayload(null), isNull);
      expect(parseReminderPayload(''), isNull);
      expect(parseReminderPayload('reminder:5'), isNull);
      expect(parseReminderPayload('habit:notanint'), isNull);
    });
  });

  group('planner payloads carry identity', () {
    test('habit occurrences carry id/dayKey', () {
      final occ = planHabitReminders(
        habitName: 'Run',
        schedule: const HabitSchedule.daily(),
        reminderTime: DateTime(2026, 11, 23, 7),
        now: DateTime(2026, 11, 23, 6),
        checkedDays: const {},
        habitId: 3,
      ).first;
      expect(occ.itemId, 3);
      expect(occ.dayKey, '2026-11-23');
      expect(occ.payload, 'habit:3:2026-11-23:Run');
    });
  });

  group('refreshDatabaseStreams', () {
    test('re-emits stream data after an out-of-band write', () async {
      final db = createTestDatabase();
      addTearDown(db.close);
      final habits = HabitRepository(db);
      final id = await habits.create(name: 'Read', color: 1);

      final emitted = <int>[];
      final sub = db
          .select(db.habitCheckins)
          .watch()
          .listen((rows) => emitted.add(rows.length));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(emitted.last, 0);

      // Simulate a background-isolate write: a separate connection to the
      // same in-memory DB is not possible, so write via a raw statement that
      // bypasses drift's notification (customStatement does not notify).
      await db.customStatement(
        'INSERT INTO habit_checkins (uuid, updated_at, habit_id, habit_uuid, date) '
        "VALUES ('bg-uuid', 0, $id, 'h-uuid', '2026-11-23')",
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      // The stream has NOT re-emitted (drift didn't see the write).
      expect(emitted.last, 0);

      // Resume refresh nudges the streams.
      refreshDatabaseStreams(db);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(emitted.last, 1);
      await sub.cancel();
    });
  });

  group('Done action semantics (repository level)', () {
    test('habit Done with target completes the goal', () async {
      final db = createTestDatabase();
      addTearDown(db.close);
      final habits = HabitRepository(db);
      final id = await habits.create(name: 'Water', color: 1, targetAmount: 8);
      // Mirrors the background handler's Done path.
      final habit = await habits.getById(id);
      await habits.checkIn(id, '2026-11-23', amount: habit?.targetAmount);
      expect((await habits.getCheckins(id)).single.amount, 8);
    });
  });

  group('timer payloads', () {
    test('timer payload round-trips the habit id', () {
      expect(parseTimerPayload('timer:7'), 7);
      expect(parseTimerPayload('timer:notanint'), isNull);
      expect(parseTimerPayload('habit:7:2026-11-23:Read'), isNull);
      expect(parseTimerPayload(''), isNull);
      expect(parseTimerPayload(null), isNull);
    });
  });

  group('timer actions (the background handler path)', () {
    late SharedPreferences prefs;
    late AppDatabase db;
    late HabitRepository habits;
    late TimerSessionStore store;

    final start = DateTime(2026, 11, 23, 9);

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      db = createTestDatabase();
      habits = HabitRepository(db);
      store = TimerSessionStore(prefs);
    });

    tearDown(() async => db.close());

    Future<int> runningHabit() async {
      final id = await habits.create(
        name: 'Focus',
        color: 1,
        targetAmount: 10,
        timed: true,
      );
      await store.save(
        HabitTimerState(
          habitId: id,
          dayKey: '2026-11-23',
          target: const Duration(minutes: 10),
          startedAt: start,
          running: true,
        ),
      );
      return id;
    }

    test('finish checks the habit in with the elapsed minutes', () async {
      final id = await runningHabit();
      // The handler parses the same payload the notification carries.
      final habitId = parseTimerPayload('timer:$id')!;

      final result = await applyTimerAction(
        db,
        prefs,
        action: kActionFinishTimer,
        habitId: habitId,
        now: start.add(const Duration(minutes: 4)),
      );

      expect(result.state, isNull);
      final rows = await habits.getCheckins(id);
      expect(rows, hasLength(1));
      expect(rows.single.date, '2026-11-23');
      expect(rows.single.amount, 4);
      expect(store.load(id), isNull);
    });

    test('finish past the target logs the target, not the overtime', () async {
      final id = await runningHabit();

      final result = await applyTimerAction(
        db,
        prefs,
        action: kActionFinishTimer,
        habitId: id,
        // A device that slept through the target must not log the wall time.
        now: start.add(const Duration(minutes: 40)),
      );

      expect(result.state, isNull);
      expect((await habits.getCheckins(id)).single.amount, 10);
      expect(store.load(id), isNull);
    });

    test('pause freezes the session and returns it for re-show', () async {
      final id = await runningHabit();

      final result = await applyTimerAction(
        db,
        prefs,
        action: kActionPauseTimer,
        habitId: id,
        now: start.add(const Duration(minutes: 4)),
      );

      expect(result.habitName, 'Focus');
      expect(result.state, isNotNull);
      expect(result.state!.running, isFalse);
      expect(result.state!.accumulated, const Duration(minutes: 4));
      expect(store.load(id)!.running, isFalse);
      expect(await habits.getCheckins(id), isEmpty);
    });

    test('Done on the target alarm logs the full target', () async {
      final id = await runningHabit();

      final result = await applyTimerAction(
        db,
        prefs,
        action: kActionDone,
        habitId: id,
        // Even tapped a little early: Done asserts the goal is complete.
        now: start.add(const Duration(minutes: 3)),
      );

      expect(result.state, isNull);
      expect((await habits.getCheckins(id)).single.amount, 10);
      expect(store.load(id), isNull);
    });

    test('an action without a session changes nothing', () async {
      final id = await habits.create(
        name: 'Focus',
        color: 1,
        targetAmount: 10,
        timed: true,
      );

      final result = await applyTimerAction(
        db,
        prefs,
        action: kActionFinishTimer,
        habitId: id,
        now: start,
      );

      expect(result.state, isNull);
      expect(await habits.getCheckins(id), isEmpty);
    });
  });
}
