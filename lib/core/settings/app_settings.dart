import 'package:flutter/foundation.dart';

import '../../domain/habit_ordering.dart';
import '../../domain/update_checker.dart';

/// User-selectable theme brightness behavior.
enum AppThemeMode {
  /// Follow the platform light/dark setting.
  system,

  /// Always light.
  light,

  /// Always dark.
  dark,
}

/// User-selectable motion behavior.
enum AppMotionMode {
  /// Playful M3 Expressive springs (overshoot/bounce). Default.
  expressive,

  /// Standard, minimal-bounce springs (reduced motion).
  standard,
}

/// Immutable bundle of user preferences persisted via `shared_preferences`.
///
/// Phase 1 covered theme, motion, and dynamic color; Phase 8 adds the default
/// reminder time and week start without breaking stored keys.
@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = AppThemeMode.system,
    this.motionMode = AppMotionMode.expressive,
    this.dynamicColor = true,
    this.defaultReminderMinutes,
    this.weekStartsOnMonday,
    this.localeCode,
    this.syncEnabled = false,
    this.syncFolderHandle,
    this.onboardingComplete = false,
    this.updateCheckMode = UpdateCheckMode.startup,
    this.lastUpdateCheckAt,
    this.appLockEnabled = false,
    this.screenshotPrivacy = false,
    this.wrapUpEnabled = true,
    this.hapticsEnabled = true,
    this.habitSort = HabitSort.manual,
  });

  final AppThemeMode themeMode;
  final AppMotionMode motionMode;

  /// Whether to derive the palette from the OS (Material You) when available.
  final bool dynamicColor;

  /// Default reminder time-of-day for new habits, as minutes since
  /// midnight (e.g. 540 = 09:00). Null = no default reminder.
  final int? defaultReminderMinutes;

  /// First weekday for calendar views. `true` = Monday (ISO), `false` =
  /// Sunday, `null` = follow the active locale (v0.16). Streaks and stats
  /// always use ISO weeks regardless of this preference.
  final bool? weekStartsOnMonday;

  /// Explicit UI language override (e.g. 'en', 'es'). Null = follow system.
  final String? localeCode;

  /// Whether file-based sync is on (v0.3.0). Off by default; requires a
  /// chosen folder.
  final bool syncEnabled;

  /// Persisted sync-folder handle: a filesystem path (desktop) or SAF tree
  /// URI (Android). Null = no folder chosen.
  final String? syncFolderHandle;

  /// Whether the first-run intro has been dismissed (v0.5.0). Stored locally
  /// per device — importing a backup never skips it on a fresh install.
  final bool onboardingComplete;

  /// How often the updater contacts GitHub. Manual checks are always allowed.
  final UpdateCheckMode updateCheckMode;

  /// Last successful/attempted update check (UTC).
  final DateTime? lastUpdateCheckAt;

  /// Require the device's own unlock method (biometrics or PIN/pattern) on
  /// launch and whenever the app returns from the background (v0.15).
  final bool appLockEnabled;

  /// Block screen capture (Android FLAG_SECURE / iOS secure layer), with a
  /// Flutter-side privacy shield on platforms that cannot do it natively.
  /// Independent of [appLockEnabled].
  final bool screenshotPrivacy;

  /// Whether the evening wrap-up ritual may open after 20:00 (v1.0). The
  /// once-per-day marker lives in shared preferences, not here.
  final bool wrapUpEnabled;

  /// Whether the app may play haptic feedback (v1.0). Independent of
  /// [motionMode]: haptics are a separate sense from motion.
  final bool hapticsEnabled;

  /// How habit lists are ordered (manual, next due, streak or name). Shared by
  /// the Habits feed and the Today dashboard (v0.50).
  final HabitSort habitSort;

  AppSettings copyWith({
    AppThemeMode? themeMode,
    AppMotionMode? motionMode,
    bool? dynamicColor,
    int? defaultReminderMinutes,
    bool? weekStartsOnMonday,
    String? localeCode,
    bool? syncEnabled,
    String? syncFolderHandle,
    bool? onboardingComplete,
    UpdateCheckMode? updateCheckMode,
    DateTime? lastUpdateCheckAt,
    bool? appLockEnabled,
    bool? screenshotPrivacy,
    bool? wrapUpEnabled,
    bool? hapticsEnabled,
    HabitSort? habitSort,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      motionMode: motionMode ?? this.motionMode,
      dynamicColor: dynamicColor ?? this.dynamicColor,
      defaultReminderMinutes:
          defaultReminderMinutes ?? this.defaultReminderMinutes,
      weekStartsOnMonday: weekStartsOnMonday ?? this.weekStartsOnMonday,
      localeCode: localeCode ?? this.localeCode,
      syncEnabled: syncEnabled ?? this.syncEnabled,
      syncFolderHandle: syncFolderHandle ?? this.syncFolderHandle,
      onboardingComplete: onboardingComplete ?? this.onboardingComplete,
      updateCheckMode: updateCheckMode ?? this.updateCheckMode,
      lastUpdateCheckAt: lastUpdateCheckAt ?? this.lastUpdateCheckAt,
      appLockEnabled: appLockEnabled ?? this.appLockEnabled,
      screenshotPrivacy: screenshotPrivacy ?? this.screenshotPrivacy,
      wrapUpEnabled: wrapUpEnabled ?? this.wrapUpEnabled,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
      habitSort: habitSort ?? this.habitSort,
    );
  }

  /// Returns a copy with the default reminder cleared (copyWith cannot null
  /// a nullable field).
  AppSettings clearDefaultReminder() {
    return AppSettings(
      themeMode: themeMode,
      motionMode: motionMode,
      dynamicColor: dynamicColor,
      defaultReminderMinutes: null,
      weekStartsOnMonday: weekStartsOnMonday,
      localeCode: localeCode,
      syncEnabled: syncEnabled,
      syncFolderHandle: syncFolderHandle,
      onboardingComplete: onboardingComplete,
      updateCheckMode: updateCheckMode,
      lastUpdateCheckAt: lastUpdateCheckAt,
      appLockEnabled: appLockEnabled,
      screenshotPrivacy: screenshotPrivacy,
      wrapUpEnabled: wrapUpEnabled,
      hapticsEnabled: hapticsEnabled,
      habitSort: habitSort,
    );
  }

  /// Returns a copy with the locale override cleared (follow system).
  AppSettings clearLocale() {
    return AppSettings(
      themeMode: themeMode,
      motionMode: motionMode,
      dynamicColor: dynamicColor,
      defaultReminderMinutes: defaultReminderMinutes,
      weekStartsOnMonday: weekStartsOnMonday,
      localeCode: null,
      syncEnabled: syncEnabled,
      syncFolderHandle: syncFolderHandle,
      onboardingComplete: onboardingComplete,
      updateCheckMode: updateCheckMode,
      lastUpdateCheckAt: lastUpdateCheckAt,
      appLockEnabled: appLockEnabled,
      screenshotPrivacy: screenshotPrivacy,
      wrapUpEnabled: wrapUpEnabled,
      hapticsEnabled: hapticsEnabled,
      habitSort: habitSort,
    );
  }

  /// Returns a copy with the sync folder cleared (and sync disabled).
  AppSettings clearSyncFolder() {
    return AppSettings(
      themeMode: themeMode,
      motionMode: motionMode,
      dynamicColor: dynamicColor,
      defaultReminderMinutes: defaultReminderMinutes,
      weekStartsOnMonday: weekStartsOnMonday,
      localeCode: localeCode,
      syncEnabled: false,
      syncFolderHandle: null,
      onboardingComplete: onboardingComplete,
      updateCheckMode: updateCheckMode,
      lastUpdateCheckAt: lastUpdateCheckAt,
      appLockEnabled: appLockEnabled,
      screenshotPrivacy: screenshotPrivacy,
      wrapUpEnabled: wrapUpEnabled,
      hapticsEnabled: hapticsEnabled,
      habitSort: habitSort,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AppSettings &&
        other.themeMode == themeMode &&
        other.motionMode == motionMode &&
        other.dynamicColor == dynamicColor &&
        other.defaultReminderMinutes == defaultReminderMinutes &&
        other.weekStartsOnMonday == weekStartsOnMonday &&
        other.localeCode == localeCode &&
        other.syncEnabled == syncEnabled &&
        other.syncFolderHandle == syncFolderHandle &&
        other.onboardingComplete == onboardingComplete &&
        other.updateCheckMode == updateCheckMode &&
        other.lastUpdateCheckAt == lastUpdateCheckAt &&
        other.appLockEnabled == appLockEnabled &&
        other.screenshotPrivacy == screenshotPrivacy &&
        other.wrapUpEnabled == wrapUpEnabled &&
        other.hapticsEnabled == hapticsEnabled &&
        other.habitSort == habitSort;
  }

  @override
  int get hashCode => Object.hash(
    themeMode,
    motionMode,
    dynamicColor,
    defaultReminderMinutes,
    weekStartsOnMonday,
    localeCode,
    syncEnabled,
    syncFolderHandle,
    onboardingComplete,
    updateCheckMode,
    lastUpdateCheckAt,
    appLockEnabled,
    screenshotPrivacy,
    wrapUpEnabled,
    hapticsEnabled,
    habitSort,
  );
}
