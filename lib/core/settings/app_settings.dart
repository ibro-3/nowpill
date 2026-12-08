import 'package:flutter/foundation.dart';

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
    this.briefingMorningMinute,
    this.briefingEveningMinute,
    this.weekStartsOnMonday,
    this.localeCode,
    this.syncEnabled = false,
    this.syncFolderHandle,
    this.onboardingComplete = false,
    this.updateCheckMode = UpdateCheckMode.startup,
    this.lastUpdateCheckAt,
    this.appLockEnabled = false,
    this.screenshotPrivacy = false,
  });

  final AppThemeMode themeMode;
  final AppMotionMode motionMode;

  /// Whether to derive the palette from the OS (Material You) when available.
  final bool dynamicColor;

  /// Default reminder time-of-day for new habits, as minutes since
  /// midnight (e.g. 540 = 09:00). Null = no default reminder.
  final int? defaultReminderMinutes;

  /// Morning briefing time-of-day, as minutes since midnight. Null = no
  /// morning briefing. The briefing is a summary notification ("3 habits
  /// due today") computed when reminders are scheduled.
  final int? briefingMorningMinute;

  /// Evening briefing time-of-day, as minutes since midnight. Null = no
  /// evening briefing.
  final int? briefingEveningMinute;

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

  AppSettings copyWith({
    AppThemeMode? themeMode,
    AppMotionMode? motionMode,
    bool? dynamicColor,
    int? defaultReminderMinutes,
    int? briefingMorningMinute,
    int? briefingEveningMinute,
    bool? weekStartsOnMonday,
    String? localeCode,
    bool? syncEnabled,
    String? syncFolderHandle,
    bool? onboardingComplete,
    UpdateCheckMode? updateCheckMode,
    DateTime? lastUpdateCheckAt,
    bool? appLockEnabled,
    bool? screenshotPrivacy,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      motionMode: motionMode ?? this.motionMode,
      dynamicColor: dynamicColor ?? this.dynamicColor,
      defaultReminderMinutes:
          defaultReminderMinutes ?? this.defaultReminderMinutes,
      briefingMorningMinute:
          briefingMorningMinute ?? this.briefingMorningMinute,
      briefingEveningMinute:
          briefingEveningMinute ?? this.briefingEveningMinute,
      weekStartsOnMonday: weekStartsOnMonday ?? this.weekStartsOnMonday,
      localeCode: localeCode ?? this.localeCode,
      syncEnabled: syncEnabled ?? this.syncEnabled,
      syncFolderHandle: syncFolderHandle ?? this.syncFolderHandle,
      onboardingComplete: onboardingComplete ?? this.onboardingComplete,
      updateCheckMode: updateCheckMode ?? this.updateCheckMode,
      lastUpdateCheckAt: lastUpdateCheckAt ?? this.lastUpdateCheckAt,
      appLockEnabled: appLockEnabled ?? this.appLockEnabled,
      screenshotPrivacy: screenshotPrivacy ?? this.screenshotPrivacy,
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
      briefingMorningMinute: briefingMorningMinute,
      briefingEveningMinute: briefingEveningMinute,
      weekStartsOnMonday: weekStartsOnMonday,
      localeCode: localeCode,
      syncEnabled: syncEnabled,
      syncFolderHandle: syncFolderHandle,
      onboardingComplete: onboardingComplete,
      updateCheckMode: updateCheckMode,
      lastUpdateCheckAt: lastUpdateCheckAt,
      appLockEnabled: appLockEnabled,
      screenshotPrivacy: screenshotPrivacy,
    );
  }

  /// Returns a copy with the morning briefing cleared.
  AppSettings clearBriefingMorning() {
    return AppSettings(
      themeMode: themeMode,
      motionMode: motionMode,
      dynamicColor: dynamicColor,
      defaultReminderMinutes: defaultReminderMinutes,
      briefingMorningMinute: null,
      briefingEveningMinute: briefingEveningMinute,
      weekStartsOnMonday: weekStartsOnMonday,
      localeCode: localeCode,
      syncEnabled: syncEnabled,
      syncFolderHandle: syncFolderHandle,
      onboardingComplete: onboardingComplete,
      updateCheckMode: updateCheckMode,
      lastUpdateCheckAt: lastUpdateCheckAt,
      appLockEnabled: appLockEnabled,
      screenshotPrivacy: screenshotPrivacy,
    );
  }

  /// Returns a copy with the evening briefing cleared.
  AppSettings clearBriefingEvening() {
    return AppSettings(
      themeMode: themeMode,
      motionMode: motionMode,
      dynamicColor: dynamicColor,
      defaultReminderMinutes: defaultReminderMinutes,
      briefingMorningMinute: briefingMorningMinute,
      briefingEveningMinute: null,
      weekStartsOnMonday: weekStartsOnMonday,
      localeCode: localeCode,
      syncEnabled: syncEnabled,
      syncFolderHandle: syncFolderHandle,
      onboardingComplete: onboardingComplete,
      updateCheckMode: updateCheckMode,
      lastUpdateCheckAt: lastUpdateCheckAt,
      appLockEnabled: appLockEnabled,
      screenshotPrivacy: screenshotPrivacy,
    );
  }

  /// Returns a copy with the locale override cleared (follow system).
  AppSettings clearLocale() {
    return AppSettings(
      themeMode: themeMode,
      motionMode: motionMode,
      dynamicColor: dynamicColor,
      defaultReminderMinutes: defaultReminderMinutes,
      briefingMorningMinute: briefingMorningMinute,
      briefingEveningMinute: briefingEveningMinute,
      weekStartsOnMonday: weekStartsOnMonday,
      localeCode: null,
      syncEnabled: syncEnabled,
      syncFolderHandle: syncFolderHandle,
      onboardingComplete: onboardingComplete,
      updateCheckMode: updateCheckMode,
      lastUpdateCheckAt: lastUpdateCheckAt,
      appLockEnabled: appLockEnabled,
      screenshotPrivacy: screenshotPrivacy,
    );
  }

  /// Returns a copy with the sync folder cleared (and sync disabled).
  AppSettings clearSyncFolder() {
    return AppSettings(
      themeMode: themeMode,
      motionMode: motionMode,
      dynamicColor: dynamicColor,
      defaultReminderMinutes: defaultReminderMinutes,
      briefingMorningMinute: briefingMorningMinute,
      briefingEveningMinute: briefingEveningMinute,
      weekStartsOnMonday: weekStartsOnMonday,
      localeCode: localeCode,
      syncEnabled: false,
      syncFolderHandle: null,
      onboardingComplete: onboardingComplete,
      updateCheckMode: updateCheckMode,
      lastUpdateCheckAt: lastUpdateCheckAt,
      appLockEnabled: appLockEnabled,
      screenshotPrivacy: screenshotPrivacy,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AppSettings &&
        other.themeMode == themeMode &&
        other.motionMode == motionMode &&
        other.dynamicColor == dynamicColor &&
        other.defaultReminderMinutes == defaultReminderMinutes &&
        other.briefingMorningMinute == briefingMorningMinute &&
        other.briefingEveningMinute == briefingEveningMinute &&
        other.weekStartsOnMonday == weekStartsOnMonday &&
        other.localeCode == localeCode &&
        other.syncEnabled == syncEnabled &&
        other.syncFolderHandle == syncFolderHandle &&
        other.onboardingComplete == onboardingComplete &&
        other.updateCheckMode == updateCheckMode &&
        other.lastUpdateCheckAt == lastUpdateCheckAt &&
        other.appLockEnabled == appLockEnabled &&
        other.screenshotPrivacy == screenshotPrivacy;
  }

  @override
  int get hashCode => Object.hash(
    themeMode,
    motionMode,
    dynamicColor,
    defaultReminderMinutes,
    briefingMorningMinute,
    briefingEveningMinute,
    weekStartsOnMonday,
    localeCode,
    syncEnabled,
    syncFolderHandle,
    onboardingComplete,
    updateCheckMode,
    lastUpdateCheckAt,
    appLockEnabled,
    screenshotPrivacy,
  );
}
