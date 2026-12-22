import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/db/app_database.dart';
import '../../data/notifications/notification_action_handler.dart';
import '../../data/repositories/habit_repository.dart';
import '../../data/repositories/providers.dart';
import '../../data/timers/timer_alerts.dart';
import '../../data/timers/timer_session_store.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../domain/habit_timer_state.dart';

/// Persisted timer sessions. SharedPreferences resolves lazily; tests seed the
/// mock values (or override this) before reading the timer provider.
final timerSessionStoreProvider = FutureProvider<TimerSessionStore>((
  ref,
) async {
  return TimerSessionStore(await SharedPreferences.getInstance());
});

/// Every habit's live timer session, keyed by habit id.
final habitTimerProvider =
    NotifierProvider<HabitTimerNotifier, Map<int, HabitTimerState>>(
      HabitTimerNotifier.new,
    );

/// Owns the device-local timer sessions: starts, pauses, resumes, finishes
/// and reconciles them against the database, mirroring each change into the
/// ongoing notification and target alarm through [TimerAlerts].
///
/// Sessions live in SharedPreferences (not the database) so a running timer
/// survives navigation and app kills without polluting synced history; only
/// the final check-in is written.
class HabitTimerNotifier extends Notifier<Map<int, HabitTimerState>> {
  @override
  Map<int, HabitTimerState> build() => const {};

  Future<TimerSessionStore> _store() =>
      ref.read(timerSessionStoreProvider.future);
  TimerAlerts get _alerts => ref.read(timerAlertsProvider);
  HabitRepository get _habits => ref.read(habitRepositoryProvider);

  Future<String> _habitName(int habitId) async =>
      (await _habits.getById(habitId))?.name ?? '';

  /// Starts a session for [habit] at [now].
  ///
  /// The timed invariant is enforced in the UI only, so the engine guards it
  /// again: nothing happens unless it is a build habit with a timed goal.
  Future<void> start(Habit habit, DateTime now) async {
    final targetMinutes = habit.targetAmount;
    if (!habit.timed ||
        targetMinutes == null ||
        habit.kind != HabitKind.build) {
      return;
    }
    final session = HabitTimerState(
      habitId: habit.id,
      dayKey: formatDate(now),
      target: Duration(
        microseconds: (targetMinutes * Duration.microsecondsPerMinute).round(),
      ),
      startedAt: now,
      running: true,
    );
    final store = await _store();
    await store.save(session);
    state = {...state, habit.id: session};
    await _alerts.showRunning(session, habit.name);
    await _alerts.scheduleTargetAlarm(session, habit.name);
  }

  /// Freezes [habitId] at [now] and replaces its alarm with a paused
  /// notification.
  Future<void> pause(int habitId, DateTime now) async {
    final store = await _store();
    await store.reload();
    // The store is authoritative: the background isolate may have paused or
    // finished this session since this isolate last read it.
    final session = store.load(habitId);
    if (session == null) {
      // Another isolate finished it: drop the ghost instead of keeping a
      // stale entry the UI would still show.
      final next = {...state}..remove(habitId);
      state = next;
      return;
    }
    if (!session.running) return;
    final paused = session.pauseAt(now);
    await store.save(paused);
    state = {...state, habitId: paused};
    final name = await _habitName(habitId);
    await _alerts.cancel(habitId);
    await _alerts.showRunning(paused, name);
  }

  /// Continues [habitId] at [now] from its accumulated elapsed time.
  Future<void> resume(int habitId, DateTime now) async {
    final store = await _store();
    await store.reload();
    final session = store.load(habitId);
    if (session == null) {
      // Another isolate finished it: drop the ghost entry.
      final next = {...state}..remove(habitId);
      state = next;
      return;
    }
    if (session.running) return;
    final resumed = session.resumeAt(now);
    await store.save(resumed);
    state = {...state, habitId: resumed};
    final name = await _habitName(habitId);
    await _alerts.showRunning(resumed, name);
    await _alerts.scheduleTargetAlarm(resumed, name);
  }

  /// Ends [habitId] at [now].
  ///
  /// With [logCheckin] the elapsed minutes are written as the session day's
  /// check-in (never lowering an amount already there); without it the
  /// session is simply discarded.
  Future<void> finish(
    int habitId,
    DateTime now, {
    required bool logCheckin,
  }) async {
    final store = await _store();
    await store.reload();
    final session = store.load(habitId);
    if (session == null) {
      // Another isolate finished it: drop the ghost instead of re-logging.
      final next = {...state}..remove(habitId);
      state = next;
      return;
    }
    if (logCheckin) {
      // Past the target, log the target, not the wall time: after a device
      // sleep the ticker fires late and the gap is not evidence of overtime
      // (reconcile and the notification's Done action cap the same way).
      final minutes = session.finishedAt(now)
          ? session.target.inMicroseconds / Duration.microsecondsPerMinute
          : session.loggedMinutesAt(now);
      await logTimerCheckin(_habits, session, minutes);
    }
    await store.clear(habitId);
    final next = {...state}..remove(habitId);
    state = next;
    await _alerts.cancel(habitId);
  }

  /// Reloads persisted sessions after an app start or resume.
  ///
  /// A finished session logs exactly one check-in for its start day, capped
  /// at the target (the app was not alive at the target, so wall time since
  /// is not evidence of overtime - an overnight kill would otherwise log
  /// hours); the store entry is cleared, so a second reconcile writes
  /// nothing. An unfinished session from a previous day is discarded without
  /// logging; a session from today keeps running.
  Future<void> reconcile(DateTime now) async {
    final store = await _store();
    // The notification background isolate writes through its own connection;
    // refresh this isolate's cache before deciding anything.
    await store.reload();
    final sessions = store.loadAll();
    if (sessions.isEmpty) {
      state = const {};
      return;
    }
    final today = formatDate(now);
    final kept = <int, HabitTimerState>{};
    for (final session in sessions) {
      if (session.finishedAt(now)) {
        // Cap at the target: the session finished while the app was away, so
        // the overtime since is unknown. Same amount as the target alarm's
        // Done action.
        await logTimerCheckin(
          _habits,
          session,
          session.target.inMicroseconds / Duration.microsecondsPerMinute,
        );
        await store.clear(session.habitId);
        await _alerts.cancel(session.habitId);
      } else if (session.dayKey != today) {
        await store.clear(session.habitId);
        await _alerts.cancel(session.habitId);
      } else {
        kept[session.habitId] = session;
      }
    }
    state = kept;
  }
}
