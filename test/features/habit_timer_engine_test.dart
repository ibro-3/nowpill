import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/data/repositories/habit_repository.dart';
import 'package:nowpill/data/repositories/providers.dart';
import 'package:nowpill/data/timers/timer_alerts.dart';
import 'package:nowpill/data/timers/timer_session_store.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/habit_timer_state.dart';
import 'package:nowpill/features/habits/habit_timer_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/test_database.dart';

/// Records alert calls instead of touching the notification plugin.
class FakeTimerAlerts implements TimerAlerts {
  final List<(HabitTimerState, String)> shown = [];
  final List<(HabitTimerState, String)> scheduled = [];
  final List<int> canceled = [];

  @override
  Future<void> showRunning(HabitTimerState state, String habitName) async {
    shown.add((state, habitName));
  }

  @override
  Future<void> scheduleTargetAlarm(
    HabitTimerState state,
    String habitName,
  ) async {
    scheduled.add((state, habitName));
  }

  @override
  Future<void> cancel(int habitId) async {
    canceled.add(habitId);
  }
}

/// Persisted timer engine (v0.70): the notifier drives the store and the
/// alert seam; every time-dependent call takes an explicit "now" so the
/// tests are a deterministic fake clock.
void main() {
  late AppDatabase db;
  late HabitRepository habits;
  late FakeTimerAlerts alerts;
  late ProviderContainer container;
  late SharedPreferences prefs;

  final start = DateTime(2026, 12, 22, 9);
  const dayKey = '2026-12-22';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = createTestDatabase();
    habits = HabitRepository(db);
    alerts = FakeTimerAlerts();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        timerAlertsProvider.overrideWithValue(alerts),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  TimerSessionStore store() => TimerSessionStore(prefs);
  HabitTimerNotifier notifier() => container.read(habitTimerProvider.notifier);

  Future<Habit> habit({
    bool timed = true,
    double? target = 10,
    HabitKind kind = HabitKind.build,
    String name = 'Focus',
  }) async {
    final id = await habits.create(
      name: name,
      color: 1,
      targetAmount: target,
      timed: timed,
      kind: kind,
    );
    return (await habits.getById(id))!;
  }

  HabitTimerState session(
    int habitId, {
    String day = dayKey,
    DateTime? startedAt,
    Duration target = const Duration(minutes: 10),
    Duration accumulated = Duration.zero,
    bool running = true,
  }) => HabitTimerState(
    habitId: habitId,
    dayKey: day,
    target: target,
    startedAt: startedAt ?? start,
    accumulated: accumulated,
    running: running,
  );

  group('start', () {
    test('persists the session and shows the running alert', () async {
      final h = await habit();

      await notifier().start(h, start);

      final stored = store().load(h.id);
      expect(stored, isNotNull);
      expect(stored!.running, isTrue);
      expect(stored.startedAt, start);
      expect(stored.target, const Duration(minutes: 10));
      expect(stored.dayKey, dayKey);

      expect(container.read(habitTimerProvider)[h.id]!.running, isTrue);
      expect(alerts.shown.single.$1.habitId, h.id);
      expect(alerts.shown.single.$2, 'Focus');
      expect(alerts.scheduled.single.$1.habitId, h.id);
    });

    test('ignores a habit that is not a timed build goal', () async {
      final untimed = await habit(timed: false);
      final noTarget = await habit(target: null);
      final quit = await habit(kind: HabitKind.quit);

      for (final h in [untimed, noTarget, quit]) {
        await notifier().start(h, start);
        expect(store().load(h.id), isNull);
      }
      expect(alerts.shown, isEmpty);
      expect(alerts.scheduled, isEmpty);
    });
  });

  group('pause and resume', () {
    test('freeze the stored elapsed time', () async {
      final h = await habit();
      await notifier().start(h, start);

      await notifier().pause(h.id, start.add(const Duration(minutes: 4)));
      final paused = store().load(h.id)!;
      expect(paused.running, isFalse);
      expect(paused.accumulated, const Duration(minutes: 4));

      await notifier().resume(h.id, DateTime(2026, 12, 22, 9, 30));
      final resumed = store().load(h.id)!;
      expect(resumed.running, isTrue);
      expect(resumed.startedAt, DateTime(2026, 12, 22, 9, 30));
      expect(resumed.accumulated, const Duration(minutes: 4));
    });

    test(
      'pause re-shows the notification and cancels the target alarm',
      () async {
        final h = await habit();
        await notifier().start(h, start);

        await notifier().pause(h.id, start.add(const Duration(minutes: 4)));

        expect(alerts.canceled, contains(h.id));
        expect(alerts.shown.last.$1.running, isFalse);
      },
    );

    test(
      'pause drops a ghost entry another isolate already finished',
      () async {
        final h = await habit();
        await notifier().start(h, start);
        expect(container.read(habitTimerProvider)[h.id], isNotNull);
        // The background isolate finished and cleared the platform store.
        SharedPreferences.setMockInitialValues({});

        await notifier().pause(h.id, start.add(const Duration(minutes: 4)));

        expect(container.read(habitTimerProvider), isEmpty);
      },
    );

    test(
      'resume drops a ghost entry another isolate already finished',
      () async {
        final h = await habit();
        await notifier().start(h, start);
        await notifier().pause(h.id, start.add(const Duration(minutes: 4)));
        expect(container.read(habitTimerProvider)[h.id], isNotNull);
        SharedPreferences.setMockInitialValues({});

        await notifier().resume(h.id, start.add(const Duration(minutes: 5)));

        expect(container.read(habitTimerProvider), isEmpty);
      },
    );
  });

  group('finish', () {
    test('logs one check-in with the elapsed minutes and clears', () async {
      final h = await habit();
      await notifier().start(h, start);

      final now = start.add(const Duration(minutes: 5));
      final expected = container
          .read(habitTimerProvider)[h.id]!
          .loggedMinutesAt(now);
      await notifier().finish(h.id, now, logCheckin: true);

      final rows = await habits.getCheckins(h.id);
      expect(rows, hasLength(1));
      expect(rows.single.date, dayKey);
      expect(rows.single.amount, expected);
      expect(store().load(h.id), isNull);
      expect(container.read(habitTimerProvider), isEmpty);
      expect(alerts.canceled, contains(h.id));
    });

    test('caps at the target when the clock is already past it', () async {
      final h = await habit();
      await notifier().start(h, start);

      // A device sleep: the tick fires hours after the 10-minute target.
      await notifier().finish(
        h.id,
        start.add(const Duration(hours: 2)),
        logCheckin: true,
      );

      final rows = await habits.getCheckins(h.id);
      expect(rows, hasLength(1));
      expect(rows.single.amount, 10);
      expect(store().load(h.id), isNull);
    });

    test('never lowers an already logged amount', () async {
      final h = await habit();
      await habits.checkIn(h.id, dayKey, amount: 30);
      await notifier().start(h, start);

      await notifier().finish(
        h.id,
        start.add(const Duration(minutes: 5)),
        logCheckin: true,
      );

      final rows = await habits.getCheckins(h.id);
      expect(rows, hasLength(1));
      expect(rows.single.amount, 30);
    });

    test('logCheckin false only clears the session', () async {
      final h = await habit();
      await notifier().start(h, start);

      await notifier().finish(
        h.id,
        start.add(const Duration(minutes: 5)),
        logCheckin: false,
      );

      expect(await habits.getCheckins(h.id), isEmpty);
      expect(store().load(h.id), isNull);
      expect(alerts.canceled, contains(h.id));
    });
  });

  group('reconcile', () {
    test('logs a finished session once at the target', () async {
      final h = await habit();
      await store().save(session(h.id));

      await notifier().reconcile(start.add(const Duration(minutes: 12)));

      final rows = await habits.getCheckins(h.id);
      expect(rows, hasLength(1));
      expect(rows.single.date, dayKey);
      // Capped at the 10-minute target: the app was not alive to observe
      // overtime, so the wall time since is not evidence of it.
      expect(rows.single.amount, 10);
      expect(store().load(h.id), isNull);

      await notifier().reconcile(start.add(const Duration(minutes: 20)));
      expect(await habits.getCheckins(h.id), hasLength(1));
    });

    test('discards an unfinished session from a previous day', () async {
      final h = await habit();
      await store().save(
        session(
          h.id,
          day: '2026-12-21',
          startedAt: DateTime(2026, 12, 21, 23, 50),
          target: const Duration(minutes: 60),
        ),
      );

      await notifier().reconcile(DateTime(2026, 12, 22, 0, 5));

      expect(await habits.getCheckins(h.id), isEmpty);
      expect(store().load(h.id), isNull);
      expect(container.read(habitTimerProvider), isEmpty);
    });

    test('logs a finished previous-day session on its start day', () async {
      final h = await habit();
      await store().save(
        session(
          h.id,
          day: '2026-12-21',
          startedAt: DateTime(2026, 12, 21, 23, 50),
        ),
      );

      await notifier().reconcile(DateTime(2026, 12, 22, 0, 0));

      final rows = await habits.getCheckins(h.id);
      expect(rows, hasLength(1));
      expect(rows.single.date, '2026-12-21');
      expect(rows.single.amount, 10);
      expect(store().load(h.id), isNull);
    });

    test('keeps a running session from today', () async {
      final h = await habit();
      await store().save(session(h.id));

      await notifier().reconcile(start.add(const Duration(minutes: 3)));

      expect(await habits.getCheckins(h.id), isEmpty);
      expect(store().load(h.id), isNotNull);
      expect(container.read(habitTimerProvider)[h.id], isNotNull);
    });

    test('reads past this isolate\'s stale preferences cache', () async {
      final h = await habit();
      // start() resolves the store provider against the current prefs.
      await notifier().start(h, start);
      // The notification background isolate finished and cleared the
      // session; its write lives in the platform store, not in this
      // isolate's cache.
      SharedPreferences.setMockInitialValues({});

      await notifier().reconcile(start.add(const Duration(minutes: 12)));

      expect(await habits.getCheckins(h.id), isEmpty);
      expect(container.read(habitTimerProvider), isEmpty);
    });
  });
}
