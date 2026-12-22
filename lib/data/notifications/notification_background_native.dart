import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../core/deep_links/deep_link_bridge.dart';
import '../../core/l10n/service_strings.dart';
import '../../domain/deep_link_parser.dart';
import '../db/app_database.dart';
import '../db/background_connection.dart';
import '../repositories/habit_repository.dart';
import 'notification_action_handler.dart';
import 'notification_service.dart';
import 'stack_nudges.dart';

/// Handles Done / Snooze actions tapped on a reminder while the app is closed
/// (Android background isolate). Opens the same database file the app uses,
/// applies the action, then closes it.
///
/// Must be a top-level function annotated `vm:entry-point` so the AOT compiler
/// keeps it. Registered via `onDidReceiveBackgroundNotificationResponse`.
@pragma('vm:entry-point')
void notificationBackgroundHandler(NotificationResponse response) {
  // The background isolate has no Riverpod scope; run async work detached.
  _handle(response);
}

Future<void> _handle(NotificationResponse response) async {
  final action = response.actionId;
  final timerHabitId = parseTimerPayload(response.payload);
  if (timerHabitId != null) {
    // Plain tap on a timer notification just opens the app.
    if (action == null || action.isEmpty) return;
    await _handleTimerAction(timerHabitId, action);
    return;
  }
  final parsed = parseReminderPayload(response.payload);
  if (parsed == null) return;
  if (action == null || action.isEmpty) {
    // Plain tap: the OS launches the app at /today. Persist the entity route
    // so the bridge can redirect once the router exists.
    final route = AppDeepLinks.routeForReminderPayload(response.payload);
    if (route != null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(DeepLinkBridge.pendingRouteKey, route);
      } catch (_) {
        // Guarded: a preferences failure must not crash the background
        // isolate; the app simply opens on Today.
      }
    }
    return;
  }

  final minutes = action == kActionSnooze10
      ? 10
      : action == kActionSnooze60
      ? 60
      : null;
  if (minutes != null) {
    await _snooze(response, parsed.label, minutes);
    return;
  }
  if (action != kActionDone) return;

  AppDatabase? db;
  try {
    db = await openBackgroundDatabase();
    await applyDoneAction(db, parsed);
    // The anchor is now done: nudge any habit stacked after it. This isolate
    // has no Riverpod scope, so it opens its own preferences ledger.
    final prefs = await SharedPreferences.getInstance();
    await runStackNudges(
      habits: HabitRepository(db),
      notifications: NotificationService(),
      ledger: PrefsNudgeLedger(prefs),
      now: DateTime.now(),
    );
  } catch (_) {
    // Guarded: a failed action must never crash the background isolate.
  } finally {
    await db?.close();
  }
}

/// Applies a Pause / Finish / Done action tapped on a timer notification
/// while the app is closed: updates the persisted session through the shared
/// action helper, then re-shows a paused timer or cancels both timer ids.
Future<void> _handleTimerAction(int habitId, String action) async {
  AppDatabase? db;
  try {
    final prefs = await SharedPreferences.getInstance();
    db = await openBackgroundDatabase();
    final result = await applyTimerAction(
      db,
      prefs,
      action: action,
      habitId: habitId,
      now: DateTime.now(),
    );
    final notifications = NotificationService();
    final paused = result.state;
    if (paused == null) {
      await notifications.cancel(habitTimerNotificationId(habitId));
      await notifications.cancel(habitTimerAlarmId(habitId));
      return;
    }
    // Paused: the target alarm no longer has a fixed time, and the ongoing
    // notification stays visible without a live chronometer (the sheet shows
    // the frozen elapsed time).
    await notifications.cancel(habitTimerAlarmId(habitId));
    await notifications.showTimerNotification(
      habitId: habitId,
      habitName: result.habitName,
      startedAt: paused.startedAt,
      running: false,
    );
  } catch (_) {
    // Guarded: a failed action must never crash the background isolate.
  } finally {
    await db?.close();
  }
}

/// Re-schedules the same reminder [minutes] from now under a snooze id (above
/// the normal reminder ranges). Uses inexact scheduling so no exact-alarm
/// permission is needed for a snooze.
Future<void> _snooze(
  NotificationResponse response,
  String label,
  int minutes,
) async {
  try {
    tzdata.initializeTimeZones();
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    final snoozeId = 2000000 + (response.id ?? 0);
    final when = tz.TZDateTime.from(
      DateTime.now().add(Duration(minutes: minutes)),
      tz.UTC,
    );
    await plugin.zonedSchedule(
      id: snoozeId,
      scheduledDate: when,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          kReminderChannelId,
          ServiceStrings.current.channelName,
          channelDescription: ServiceStrings.current.channelDescription,
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      title: ServiceStrings.current.title,
      body: label,
      payload: response.payload,
    );
  } catch (_) {
    // Guarded: snooze failure must not crash the isolate.
  }
}
