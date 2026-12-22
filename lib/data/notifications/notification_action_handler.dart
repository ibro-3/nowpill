import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/date_utils.dart';
import '../../domain/habit_timer_state.dart';
import '../db/app_database.dart';
import '../repositories/habit_repository.dart';
import '../timers/timer_session_store.dart';

// The background-isolate entry point touches dart:ffi (via drift/native), so
// it lives behind a conditional export: native platforms get the real
// handler, web gets a no-op (web reminders have no background actions).
export 'notification_background_stub.dart'
    if (dart.library.io) 'notification_background_native.dart';

/// Android notification action ids.
const String kActionDone = 'done';
const String kActionSnooze10 = 'snooze10';
const String kActionSnooze60 = 'snooze60';
const String kActionPauseTimer = 'timerPause';
const String kActionFinishTimer = 'timerFinish';

/// Id of the ongoing timer notification for [habitId]. Above every reminder
/// range (reminders start at 100000).
int habitTimerNotificationId(int habitId) => 900000 + habitId;

/// Id of the target-time timer alarm for [habitId].
int habitTimerAlarmId(int habitId) => 910000 + habitId;

/// Parses a reminder payload (`habit:<id>:<dayKey>:<label>`).
({String kind, int id, String? dayKey, String label})? parseReminderPayload(
  String? payload,
) {
  if (payload == null || payload.isEmpty) return null;
  final parts = payload.split(':');
  if (parts.length < 2) return null;
  final id = int.tryParse(parts[1]);
  if (id == null) return null;
  if (parts[0] == 'habit') {
    return (
      kind: 'habit',
      id: id,
      dayKey: parts.length > 2 ? parts[2] : null,
      label: parts.length > 3 ? parts.sublist(3).join(':') : '',
    );
  }
  return null;
}

/// Parses a timer payload (`timer:<habitId>`).
int? parseTimerPayload(String? payload) {
  if (payload == null || payload.isEmpty) return null;
  final parts = payload.split(':');
  if (parts.length != 2 || parts[0] != 'timer') return null;
  return int.tryParse(parts[1]);
}

/// Applies the Done action through the repositories (so `updatedAt` is stamped
/// and sync picks it up). Shared by the background isolate (own connection)
/// and the foreground handler (the app's shared connection). Guarded: a
/// failed action must never crash the caller.
Future<void> applyDoneAction(
  AppDatabase db,
  ({String kind, int id, String? dayKey, String label}) parsed,
) async {
  try {
    if (parsed.kind != 'habit') return;
    final dayKey = parsed.dayKey?.isNotEmpty == true
        ? parsed.dayKey!
        : formatDate(DateTime.now());
    final habits = HabitRepository(db);
    final habit = await habits.getById(parsed.id);
    // Measurable habits: Done completes the whole goal.
    await habits.checkIn(parsed.id, dayKey, amount: habit?.targetAmount);
  } catch (_) {
    // Guarded.
  }
}

/// Writes the timer's [minutes] as the check-in for the session's start day.
///
/// Runs from the notifier and from the background isolate, so it compares the
/// existing row's amount first (like `HealthAutoCheckinService`): a later run
/// never lowers an amount another path already logged, and a deleted habit is
/// skipped instead of failing the foreign key.
Future<void> logTimerCheckin(
  HabitRepository habits,
  HabitTimerState session,
  double minutes,
) async {
  if (await habits.getById(session.habitId) == null) return;
  final existing = await habits.getCheckinsInRange(
    session.habitId,
    session.dayKey,
    session.dayKey,
  );
  if (existing.isNotEmpty &&
      (existing.first.amount ?? double.infinity) >= minutes) {
    return;
  }
  await habits.checkIn(session.habitId, session.dayKey, amount: minutes);
}

/// Applies a timer notification action to the persisted session.
///
/// * Pause freezes the elapsed time and returns the paused state, which the
///   caller re-shows in the ongoing notification.
/// * Finish logs the elapsed minutes, capped at the target once the session is
///   already past it (the same rule as `HabitTimerNotifier.finish`); Done (the
///   target alarm) logs the full target because the user asserts the goal is
///   complete. Both clear the session and return a null state so the caller
///   cancels the notification ids.
///
/// The habit name is returned so a re-shown notification keeps its label.
Future<({HabitTimerState? state, String habitName})> applyTimerAction(
  AppDatabase db,
  SharedPreferences prefs, {
  required String action,
  required int habitId,
  required DateTime now,
}) async {
  final store = TimerSessionStore(prefs);
  final habits = HabitRepository(db);
  final habit = await habits.getById(habitId);
  final habitName = habit?.name ?? '';
  final session = store.load(habitId);
  if (session == null) return (state: null, habitName: habitName);
  switch (action) {
    case kActionPauseTimer:
      final paused = session.pauseAt(now);
      await store.save(paused);
      return (state: paused, habitName: habitName);
    case kActionFinishTimer:
      final minutes = session.finishedAt(now)
          ? session.target.inMicroseconds / Duration.microsecondsPerMinute
          : session.loggedMinutesAt(now);
      await logTimerCheckin(habits, session, minutes);
      await store.clear(habitId);
      return (state: null, habitName: habitName);
    case kActionDone:
      await logTimerCheckin(
        habits,
        session,
        session.target.inMicroseconds / Duration.microsecondsPerMinute,
      );
      await store.clear(habitId);
      return (state: null, habitName: habitName);
    default:
      return (state: null, habitName: habitName);
  }
}
