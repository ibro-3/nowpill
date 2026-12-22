import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../core/l10n/service_strings.dart';
import '../../core/platform/error_log.dart';
import '../../domain/reminder_planner.dart';
import 'notification_action_handler.dart';

/// Android notification channel for habit reminders.
const String kReminderChannelId = 'nowpill_reminders';
const String kReminderChannelName = 'Reminders';
const String kReminderChannelDescription =
    'Habit reminders scheduled by NowPill.';

/// iOS notification category carrying the Done / Snooze actions.
const String kIosReminderCategory = 'nowpill_reminder_actions';

/// iOS notification category for the timer alarm: Done only (a snoozed timer
/// alarm is meaningless; the session keeps running).
const String kIosTimerCategory = 'nowpill_timer_actions';

/// Platform-agnostic notification scheduling.
///
/// * **Android / iOS / macOS** — OS-level `zonedSchedule` so reminders fire
///   even when the app is closed. Android uses exact alarms when permitted and
///   gracefully falls back to inexact otherwise.
///
/// All methods are safe to call in widget tests: plugin failures are swallowed
/// so a missing platform handler never crashes the UI.
class NotificationService {
  NotificationService({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;

  /// Whether this platform can schedule OS-level notifications.
  bool get supportsOsScheduling {
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  /// Whether reminders are a complete no-op on this platform.
  bool get isNoOp => false;

  /// Initializes the plugin and the timezone database. Idempotent.
  Future<void> initialize() async {
    if (_initialized) return;
    try {
      tzdata.initializeTimeZones();
      try {
        final info = await FlutterTimezone.getLocalTimezone();
        tz.setLocalLocation(tz.getLocation(info.identifier));
      } catch (_) {
        // Fall back to UTC if the platform timezone is unavailable.
        tz.setLocalLocation(tz.UTC);
      }

      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      final labels = ServiceStrings.current;
      final ios = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
        notificationCategories: [
          DarwinNotificationCategory(
            kIosReminderCategory,
            actions: [
              DarwinNotificationAction.plain(kActionDone, labels.done),
              DarwinNotificationAction.plain(kActionSnooze10, labels.snooze10),
              DarwinNotificationAction.plain(kActionSnooze60, labels.snooze60),
            ],
          ),
          DarwinNotificationCategory(
            kIosTimerCategory,
            actions: [DarwinNotificationAction.plain(kActionDone, labels.done)],
          ),
        ],
      );
      await _plugin.initialize(
        settings: InitializationSettings(android: android, iOS: ios),
        onDidReceiveNotificationResponse: _onResponse,
        onDidReceiveBackgroundNotificationResponse:
            notificationBackgroundHandler,
      );

      if (defaultTargetPlatform == TargetPlatform.android) {
        await _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.createNotificationChannel(
              const AndroidNotificationChannel(
                kReminderChannelId,
                kReminderChannelName,
                description: kReminderChannelDescription,
                importance: Importance.high,
              ),
            );
      }
      _initialized = true;
    } catch (_) {
      // No platform handler (e.g. widget tests): stay uninitialized but never
      // throw. Scheduling calls below are individually guarded.
    }
  }

  /// The Android schedule mode: exact when the OS permits it, inexact
  /// otherwise. Non-Android platforms ignore this value.
  Future<AndroidScheduleMode> _androidScheduleMode() async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return AndroidScheduleMode.exactAllowWhileIdle;
    }
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final canExact = await android?.canScheduleExactNotifications();
      return canExact == true
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle;
    } catch (_) {
      return AndroidScheduleMode.inexactAllowWhileIdle;
    }
  }

  NotificationDetails _details({ReminderOccurrence? occ}) {
    final labels = ServiceStrings.current;
    return NotificationDetails(
      android: AndroidNotificationDetails(
        kReminderChannelId,
        labels.channelName,
        channelDescription: labels.channelDescription,
        importance: Importance.high,
        priority: Priority.high,
        // Done / Snooze actions (Phase 22). Handled in a background isolate
        // when the app is closed; see notificationBackgroundHandler.
        actions: occ == null
            ? null
            : [
                AndroidNotificationAction(kActionDone, labels.done),
                AndroidNotificationAction(kActionSnooze10, labels.snooze10),
                AndroidNotificationAction(kActionSnooze60, labels.snooze60),
              ],
      ),
      iOS: DarwinNotificationDetails(
        categoryIdentifier: occ == null ? null : kIosReminderCategory,
      ),
    );
  }

  /// Foreground notification/action response. The provider wiring routes
  /// action taps through the shared database; a plain tap opens the app.
  void _onResponse(NotificationResponse response) {
    onActionResponse?.call(response);
  }

  /// Set by the provider wiring so foreground action taps (app open) apply
  /// through the shared database instead of being ignored.
  void Function(NotificationResponse response)? onActionResponse;

  /// Schedules a batch of reminders (replacing any prior ones for the same
  /// ids).
  Future<void> scheduleAll(
    Iterable<ReminderOccurrence> occurrences, {
    required int Function(ReminderOccurrence, int) idFor,
  }) async {
    await initialize();
    final mode = await _androidScheduleMode();
    var slot = 0;
    for (final occ in occurrences) {
      final id = idFor(occ, slot);
      await _scheduleOne(id, occ, mode);
      slot++;
    }
  }

  Future<void> _scheduleOne(
    int id,
    ReminderOccurrence occ,
    AndroidScheduleMode mode,
  ) async {
    final labels = ServiceStrings.current;
    try {
      if (supportsOsScheduling) {
        final when = tz.TZDateTime.from(occ.when, tz.local);
        await _plugin.zonedSchedule(
          id: id,
          scheduledDate: when,
          notificationDetails: _details(occ: occ),
          androidScheduleMode: mode,
          title: labels.title,
          body: occ.label,
          payload: occ.payload,
        );
      }
    } catch (_) {
      // Guarded: a scheduling failure must not break the UI flow.
    }
  }

  /// Cancels a single reminder by id.
  ///
  /// Initializes first: the background isolate builds its own service and
  /// cancels without any earlier call, and cancelling on an uninitialized
  /// plugin silently does nothing (leaving the ongoing timer notification
  /// behind after Finish/Done).
  Future<void> cancel(int id) async {
    await initialize();
    try {
      await _plugin.cancel(id: id);
    } catch (error, stack) {
      // A failed cancel must not break the caller, but it is a real platform
      // error: keep it in the diagnostics log instead of dropping it.
      ErrorLog.instance.record(error, stack);
    }
  }

  /// Cancels every pending reminder. Initializes first, like [cancel].
  Future<void> cancelAll() async {
    await initialize();
    try {
      await _plugin.cancelAll();
    } catch (error, stack) {
      ErrorLog.instance.record(error, stack);
    }
  }

  /// Shows a notification immediately (used for manual-fire verification and
  /// the in-app timer fallback). Returns true when the platform accepted it.
  Future<bool> showNow({
    required int id,
    required String title,
    required String body,
  }) async {
    await initialize();
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: _details(),
        payload: 'reminder:$id',
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Re-shows a reminder after a snooze delay under a dedicated id (above the
  /// normal reminder ranges). Inexact scheduling — no exact-alarm permission
  /// needed. Shared by the foreground action path.
  Future<void> snooze({
    required int id,
    required DateTime when,
    required String label,
    required String payload,
  }) async {
    final labels = ServiceStrings.current;
    await initialize();
    if (!supportsOsScheduling) return;
    final mode = await _androidScheduleMode();
    await _plugin.zonedSchedule(
      id: id,
      scheduledDate: tz.TZDateTime.from(when, tz.local),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          kReminderChannelId,
          labels.channelName,
          channelDescription: labels.channelDescription,
          importance: Importance.high,
          priority: Priority.high,
          actions: [
            AndroidNotificationAction(kActionDone, labels.done),
            AndroidNotificationAction(kActionSnooze10, labels.snooze10),
            AndroidNotificationAction(kActionSnooze60, labels.snooze60),
          ],
        ),
        iOS: const DarwinNotificationDetails(
          categoryIdentifier: kIosReminderCategory,
        ),
      ),
      androidScheduleMode: mode == AndroidScheduleMode.exactAllowWhileIdle
          ? AndroidScheduleMode.inexactAllowWhileIdle
          : mode,
      title: labels.title,
      body: label,
      payload: payload,
    );
  }

  /// Shows (or refreshes) the ongoing timer notification.
  ///
  /// The Android chronometer counts down to [targetAt] when given, otherwise
  /// up from [startedAt]; a paused timer shows no chronometer. Pause/Finish
  /// actions are only offered while [running]. iOS has no ongoing
  /// notification surface, so it gets nothing here (`[ENV]`).
  Future<void> showTimerNotification({
    required int habitId,
    required String habitName,
    required DateTime startedAt,
    DateTime? targetAt,
    required bool running,
  }) async {
    await initialize();
    final labels = ServiceStrings.current;
    try {
      await _plugin.show(
        id: habitTimerNotificationId(habitId),
        title: labels.timerTitle,
        body: habitName,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            kReminderChannelId,
            labels.channelName,
            channelDescription: labels.channelDescription,
            importance: Importance.high,
            priority: Priority.high,
            ongoing: true,
            autoCancel: false,
            onlyAlertOnce: true,
            usesChronometer: running,
            chronometerCountDown: running && targetAt != null,
            when: (running ? targetAt ?? startedAt : startedAt)
                .millisecondsSinceEpoch,
            showWhen: running,
            actions: [
              if (running)
                AndroidNotificationAction(kActionPauseTimer, labels.timerPause),
              AndroidNotificationAction(kActionFinishTimer, labels.done),
            ],
          ),
        ),
        payload: 'timer:$habitId',
      );
    } catch (_) {
      // Guarded: a notification failure must not break the timer.
    }
  }

  /// Schedules the target-time timer alarm with a Done action.
  Future<void> scheduleTimerAlarm({
    required int habitId,
    required String habitName,
    required DateTime targetAt,
  }) async {
    await initialize();
    if (!supportsOsScheduling) return;
    final labels = ServiceStrings.current;
    final mode = await _androidScheduleMode();
    try {
      await _plugin.zonedSchedule(
        id: habitTimerAlarmId(habitId),
        scheduledDate: tz.TZDateTime.from(targetAt, tz.local),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            kReminderChannelId,
            labels.channelName,
            channelDescription: labels.channelDescription,
            importance: Importance.high,
            priority: Priority.high,
            actions: [AndroidNotificationAction(kActionDone, labels.done)],
          ),
          iOS: const DarwinNotificationDetails(
            categoryIdentifier: kIosTimerCategory,
          ),
        ),
        androidScheduleMode: mode,
        title: labels.timerTitle,
        body: habitName,
        payload: 'timer:$habitId',
      );
    } catch (_) {
      // Guarded: a scheduling failure must not break the timer.
    }
  }
}
