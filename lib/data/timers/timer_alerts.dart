import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/habit_timer_state.dart';
import '../notifications/notification_action_handler.dart';
import '../notifications/notification_service.dart';
import '../repositories/providers.dart';

// The id helpers are notification vocabulary shared with the service and the
// background isolate (defined there so that graph stays plugin-free); the
// alerts seam re-exposes them for its consumers.
export '../notifications/notification_action_handler.dart'
    show habitTimerAlarmId, habitTimerNotificationId;

/// The notification side of the timer engine, behind a seam so tests (and
/// platforms without an ongoing-notification surface) never touch the plugin.
abstract interface class TimerAlerts {
  /// Shows or refreshes the ongoing notification for [state].
  Future<void> showRunning(HabitTimerState state, String habitName);

  /// Schedules the target-time alarm for [state].
  Future<void> scheduleTargetAlarm(HabitTimerState state, String habitName);

  /// Cancels both timer notification ids for [habitId].
  Future<void> cancel(int habitId);
}

/// The platform-backed alerts, wired to the shared [NotificationService].
final timerAlertsProvider = Provider<TimerAlerts>((ref) {
  return NotificationTimerAlerts(ref.watch(notificationServiceProvider));
});

/// [TimerAlerts] over [NotificationService].
///
/// iOS cannot show an ongoing notification, so it only gets the target
/// alarm; that half is `[ENV]` (no Mac to verify).
class NotificationTimerAlerts implements TimerAlerts {
  NotificationTimerAlerts(this._notifications);

  final NotificationService _notifications;

  @override
  Future<void> showRunning(HabitTimerState state, String habitName) async {
    // [ENV] iOS has no ongoing-notification surface; the target alarm is the
    // only timer affordance there (unverified: no Mac on this machine).
    if (defaultTargetPlatform == TargetPlatform.iOS) return;
    await _notifications.showTimerNotification(
      habitId: state.habitId,
      habitName: habitName,
      startedAt: state.startedAt,
      targetAt: state.running ? _targetAt(state) : null,
      running: state.running,
    );
  }

  @override
  Future<void> scheduleTargetAlarm(
    HabitTimerState state,
    String habitName,
  ) async {
    // A paused timer has no fixed target time; the alarm is rescheduled on
    // resume.
    if (!state.running) return;
    await _notifications.scheduleTimerAlarm(
      habitId: state.habitId,
      habitName: habitName,
      targetAt: _targetAt(state),
    );
  }

  @override
  Future<void> cancel(int habitId) async {
    await _notifications.cancel(habitTimerNotificationId(habitId));
    await _notifications.cancel(habitTimerAlarmId(habitId));
  }

  /// The wall-clock time the target is reached if the timer keeps running.
  DateTime _targetAt(HabitTimerState state) =>
      state.startedAt.add(state.target - state.accumulated);
}
