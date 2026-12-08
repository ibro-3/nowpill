import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../core/l10n/service_strings.dart';
import '../../domain/reminder_planner.dart';
import 'notification_action_handler.dart';

/// Android notification channel for habit reminders.
const String kReminderChannelId = 'nowpill_reminders';
const String kReminderChannelName = 'Reminders';
const String kReminderChannelDescription =
    'Habit reminders scheduled by NowPill.';

/// iOS notification category carrying the Done / Snooze actions.
const String kIosReminderCategory = 'nowpill_reminder_actions';

/// Platform-agnostic notification scheduling.
///
/// * **Android / iOS / macOS** — OS-level `zonedSchedule` so reminders fire
///   even when the app is closed. Android uses exact alarms when permitted and
///   gracefully falls back to inexact otherwise.
/// * **Linux** — the desktop plugin only supports immediate notifications, so
///   reminders are kept as in-app timers (fire while the app runs) and can be
///   fired immediately for verification.
/// * **Web** — the browser plugin also only supports immediate notifications
///   (via a service worker), so reminders use the same in-app timer fallback:
///   they fire while the tab is open. Permission is requested on user gesture;
///   unsupported browsers (no Notification API / service workers) degrade to a
///   no-op with a UI hint.
///
/// All methods are safe to call in widget tests: plugin failures are swallowed
/// so a missing platform handler never crashes the UI.
class NotificationService {
  NotificationService({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;

  /// In-app fallback timers (Linux + web), keyed by notification id. These
  /// fire only while the app/tab is running.
  final Map<int, Timer> _fallbackTimers = {};

  /// Whether this platform can schedule OS-level notifications.
  bool get supportsOsScheduling {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  /// Whether reminders are a complete no-op on this platform. No supported
  /// platform is a pure no-op anymore; unsupported web browsers degrade via
  /// guarded failures (see [webSupported]).
  bool get isNoOp => false;

  /// Whether the browser exposes the Notification API (web only; always true
  /// on other platforms). False in very old browsers / restricted contexts.
  bool get webSupported {
    if (!kIsWeb) return true;
    try {
      return WebFlutterLocalNotificationsPlugin.isSupported;
    } catch (_) {
      return false;
    }
  }

  /// Initializes the plugin and the timezone database. Idempotent.
  Future<void> initialize() async {
    if (_initialized) return;
    try {
      if (kIsWeb) {
        // Registers the plugin's notification service worker. Fails gracefully
        // when service workers are unavailable (private mode, old browsers).
        await _plugin.initialize(
          settings: const InitializationSettings(
            web: WebInitializationSettings(),
          ),
        );
        _initialized = true;
        return;
      }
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
        ],
      );
      const linux = LinuxInitializationSettings(
        defaultActionName: 'Open NowPill',
      );
      await _plugin.initialize(
        settings: InitializationSettings(
          android: android,
          iOS: ios,
          linux: linux,
        ),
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
        // Briefings are summaries, not single habits: no actions.
        actions: occ == null || occ.isBriefing
            ? null
            : [
                AndroidNotificationAction(kActionDone, labels.done),
                AndroidNotificationAction(kActionSnooze10, labels.snooze10),
                AndroidNotificationAction(kActionSnooze60, labels.snooze60),
              ],
      ),
      iOS: DarwinNotificationDetails(
        categoryIdentifier: occ == null || occ.isBriefing
            ? null
            : kIosReminderCategory,
      ),
      linux: const LinuxNotificationDetails(),
      web: const WebNotificationDetails(),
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
  /// ids). On Linux and web these become in-app timers.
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
      // Already due — e.g. a 0-delay stacked prompt, whose time passes
      // during the awaits before this call. Show it immediately (with
      // the occurrence's own details/payload) instead of scheduling in
      // the past: on the timer fallback a negative delay would be
      // dropped, and on OS platforms a past zoned schedule races the
      // next cancel-all reschedule.
      if (!occ.when.isAfter(DateTime.now())) {
        await _showOccurrence(id, occ);
        return;
      }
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
      } else {
        // Linux / web: in-app timer fallback (fires only while the app runs).
        _fallbackTimers[id]?.cancel();
        final delay = occ.when.difference(DateTime.now());
        if (delay.isNegative) return;
        _fallbackTimers[id] = Timer(delay, () {
          _fallbackTimers.remove(id);
          showNow(id: id, title: labels.title, body: occ.label);
        });
      }
    } catch (_) {
      // Guarded: a scheduling failure must not break the UI flow.
    }
  }

  /// Shows [occ] immediately with its own details and payload (so the
  /// Done/Snooze actions apply), for occurrences already due when
  /// scheduling reaches them.
  Future<void> _showOccurrence(int id, ReminderOccurrence occ) async {
    final labels = ServiceStrings.current;
    await _plugin.show(
      id: id,
      title: labels.title,
      body: occ.label,
      notificationDetails: _details(occ: occ),
      payload: occ.payload,
    );
  }

  /// Cancels a single reminder by id (OS schedule or in-app timer).
  Future<void> cancel(int id) async {
    _fallbackTimers.remove(id)?.cancel();
    if (kIsWeb) return; // web has no OS-level pending notifications
    try {
      await _plugin.cancel(id: id);
    } catch (_) {}
  }

  /// Cancels every pending reminder.
  Future<void> cancelAll() async {
    for (final timer in _fallbackTimers.values) {
      timer.cancel();
    }
    _fallbackTimers.clear();
    if (kIsWeb) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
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
    if (!supportsOsScheduling) {
      // Linux / web fallback: in-app timer.
      _fallbackTimers[id]?.cancel();
      final delay = when.difference(DateTime.now());
      if (delay.isNegative) return;
      _fallbackTimers[id] = Timer(delay, () {
        _fallbackTimers.remove(id);
        showNow(id: id, title: labels.title, body: label);
      });
      return;
    }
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
        linux: const LinuxNotificationDetails(),
        web: const WebNotificationDetails(),
      ),
      androidScheduleMode: mode == AndroidScheduleMode.exactAllowWhileIdle
          ? AndroidScheduleMode.inexactAllowWhileIdle
          : mode,
      title: labels.title,
      body: label,
      payload: payload,
    );
  }

  /// Releases in-app fallback timers. Called when the provider scope closes.
  void dispose() {
    for (final timer in _fallbackTimers.values) {
      timer.cancel();
    }
    _fallbackTimers.clear();
  }
}
