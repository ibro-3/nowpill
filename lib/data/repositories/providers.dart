import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/deep_links/deep_link_bridge.dart';
import '../../core/platform/health_service.dart';
import '../../domain/deep_link_parser.dart';
import '../backup/auto_backup_service.dart';
import '../db/app_database.dart';
import '../export/backup_service.dart';
import '../export/export_service.dart';
import '../health/health_auto_checkin_service.dart';
import '../notifications/notification_action_handler.dart';
import '../notifications/notification_permission_service.dart';
import '../notifications/notification_service.dart';
import '../notifications/reminder_coordinator.dart';
import '../notifications/stack_nudges.dart';
import '../sync/device_identity.dart';
import '../widget/widget_action_handler.dart';
import '../widget/widget_bridge_service.dart';
import '../widget/widget_snapshot_controller.dart';
import 'chat_repository.dart';
import 'habit_repository.dart';

part 'providers.g.dart';

/// The single shared [AppDatabase] instance for the app.
///
/// Disposed when the provider scope closes. Tests override this with an
/// in-memory database.
@Riverpod(keepAlive: true)
AppDatabase appDatabase(Ref ref) {
  final db = AppDatabase(deviceId: bootDeviceId);
  ref.onDispose(db.close);
  return db;
}

@Riverpod(keepAlive: true)
HabitRepository habitRepository(Ref ref) {
  return HabitRepository(ref.watch(appDatabaseProvider));
}

@Riverpod(keepAlive: true)
ChatRepository chatRepository(Ref ref) {
  return ChatRepository(ref.watch(appDatabaseProvider));
}

@Riverpod(keepAlive: true)
ExportService exportService(Ref ref) {
  return ExportService(ref.watch(appDatabaseProvider));
}

@Riverpod(keepAlive: true)
NotificationPermissionService notificationPermissionService(Ref ref) {
  return NotificationPermissionService();
}

@Riverpod(keepAlive: true)
Future<BackupService> backupService(Ref ref) async {
  final docs = await getApplicationDocumentsDirectory();
  return BackupService(
    ref.watch(exportServiceProvider),
    voiceDirectoryPath: p.join(docs.path, 'voice'),
  );
}

/// Rotating daily local backups (Phase 20). The directory resolves lazily so
/// tests can override the provider with a temp-dir instance.
@Riverpod(keepAlive: true)
Future<AutoBackupService> autoBackupService(Ref ref) async {
  final docs = await getApplicationDocumentsDirectory();
  return AutoBackupService(
    backup: await ref.watch(backupServiceProvider.future),
    directoryPath: p.join(docs.path, 'nowpill-backups'),
  );
}

@Riverpod(keepAlive: true)
NotificationService notificationService(Ref ref) {
  final service = NotificationService();
  final db = ref.watch(appDatabaseProvider);
  // Foreground action taps (app open) apply through the shared database —
  // the background handler only runs while the app is closed.
  service.onActionResponse = (response) async {
    final parsed = parseReminderPayload(response.payload);
    if (parsed == null) return;
    final action = response.actionId;
    if (action == null || action.isEmpty) {
      // Plain tap: open the entity the reminder was about. Done/Snooze stay
      // data-only actions and never navigate.
      final route = AppDeepLinks.routeForReminderPayload(response.payload);
      if (route != null) DeepLinkBridge.instance.openRoute(route);
      return;
    }
    if (action == kActionDone) {
      await applyDoneAction(db, parsed);
      // Surface the write to the reactive UI immediately.
      refreshDatabaseStreams(db);
      return;
    }
    final minutes = action == kActionSnooze10
        ? 10
        : action == kActionSnooze60
        ? 60
        : null;
    if (minutes == null) return;
    try {
      await service.snooze(
        id: 2000000 + (response.id ?? 0),
        when: DateTime.now().add(Duration(minutes: minutes)),
        label: parsed.label,
        payload: response.payload ?? '',
      );
    } catch (_) {
      // Guarded: snooze failure must not break the app.
    }
  };
  return service;
}

/// The reactive reminder scheduler. Watching this provider (e.g. from the app
/// shell) starts it; it reschedules on every habit/check-in change.
@Riverpod(keepAlive: true)
ReminderCoordinator reminderCoordinator(Ref ref) {
  final coordinator = ReminderCoordinator(
    habits: ref.watch(habitRepositoryProvider),
    notifications: ref.watch(notificationServiceProvider),
    // The per-day nudge dedupe lives in device preferences; resolved lazily
    // because SharedPreferences loads asynchronously.
    ledgerResolver: () async =>
        PrefsNudgeLedger(await SharedPreferences.getInstance()),
  );
  ref.onDispose(coordinator.dispose);
  coordinator.start();
  return coordinator;
}

/// Platform health reads (Health Connect / HealthKit; unsupported elsewhere).
@Riverpod(keepAlive: true)
HealthService healthService(Ref ref) => PluginHealthService();

/// Opt-in health → check-in bridge. The app shell runs it on start/resume.
@Riverpod(keepAlive: true)
HealthAutoCheckinService healthAutoCheckin(Ref ref) {
  return HealthAutoCheckinService(
    habits: ref.watch(habitRepositoryProvider),
    health: ref.watch(healthServiceProvider),
  );
}

@Riverpod(keepAlive: true)
WidgetBridgeService widgetBridgeService(Ref ref) {
  final service = WidgetBridgeService();
  final db = ref.watch(appDatabaseProvider);
  // Foreground widget taps (app open): the Kotlin receiver routes them to
  // this live engine instead of spawning a headless one. Apply through the
  // shared database, surface the write to the reactive UI, and return the
  // fresh snapshot JSON so Kotlin re-renders every widget instance.
  const channel = MethodChannel('app.nowpill/widget_action');
  channel.setMethodCallHandler((call) async {
    if (call.method != 'apply') return null;
    final parsed = parseWidgetActionPayload(call.arguments as String?);
    if (parsed == null) return null;
    final snapshot = parsed.habitId != null
        ? await applyWidgetCheckIn(db, parsed.habitId!)
        : parsed.habitName != null
        ? await applyWidgetCheckInByName(db, parsed.habitName!)
        : null;
    refreshDatabaseStreams(db);
    return snapshot == null ? null : jsonEncode(snapshot.toJson());
  });
  ref.onDispose(() => channel.setMethodCallHandler(null));
  return service;
}

/// The reactive home-screen widget updater. Watching this provider (e.g. from
/// the app shell) starts it; it pushes a fresh snapshot on every data change.
@Riverpod(keepAlive: true)
WidgetSnapshotController widgetSnapshotController(Ref ref) {
  final controller = WidgetSnapshotController(
    habits: ref.watch(habitRepositoryProvider),
    bridge: ref.watch(widgetBridgeServiceProvider),
  );
  ref.onDispose(controller.dispose);
  controller.start();
  return controller;
}
