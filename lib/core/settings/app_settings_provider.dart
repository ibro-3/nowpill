import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/platform/logged_async_value.dart';
import '../../domain/habit_ordering.dart';
import '../../domain/update_checker.dart';
import 'app_settings.dart';

part 'app_settings_provider.g.dart';

const _kThemeMode = 'settings.themeMode';
const _kMotionMode = 'settings.motionMode';
const _kDynamicColor = 'settings.dynamicColor';
const _kDefaultReminderMinutes = 'settings.defaultReminderMinutes';
const _kWeekStartsOnMonday = 'settings.weekStartsOnMonday';
const _kLocaleCode = 'settings.localeCode';
const _kSyncEnabled = 'settings.syncEnabled';
const _kSyncFolderHandle = 'settings.syncFolderHandle';
const _kOnboardingComplete = 'settings.onboardingComplete';
const _kUpdateCheckMode = 'settings.updateCheckMode';
const _kLastUpdateCheckAt = 'settings.lastUpdateCheckAt';
const _kAppLockEnabled = 'settings.appLockEnabled';
const _kScreenshotPrivacy = 'settings.screenshotPrivacy';
const _kWrapUpEnabled = 'settings.wrapUpEnabled';
const _kHapticsEnabled = 'settings.hapticsEnabled';
const _kHabitSort = 'settings.habitSort';

/// Loads and persists [AppSettings].
///
/// Exposes an [AsyncValue] so the UI can show a splash while preferences load,
/// then mutate settings synchronously afterwards. Mutations update state
/// optimistically and persist in the background.
@Riverpod(keepAlive: true)
class AppSettingsNotifier extends _$AppSettingsNotifier {
  SharedPreferences? _prefs;

  @override
  Future<AppSettings> build() async {
    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;
    return AppSettings(
      themeMode: _decodeTheme(prefs.getString(_kThemeMode)),
      motionMode: _decodeMotion(prefs.getString(_kMotionMode)),
      dynamicColor: prefs.getBool(_kDynamicColor) ?? true,
      defaultReminderMinutes: prefs.getInt(_kDefaultReminderMinutes),
      // Null means "follow the active locale"; only an explicit user choice
      // is stored, so existing installs keep their saved value.
      weekStartsOnMonday: prefs.getBool(_kWeekStartsOnMonday),
      localeCode: prefs.getString(_kLocaleCode),
      syncEnabled: prefs.getBool(_kSyncEnabled) ?? false,
      syncFolderHandle: prefs.getString(_kSyncFolderHandle),
      onboardingComplete: prefs.getBool(_kOnboardingComplete) ?? false,
      updateCheckMode: _decodeUpdateMode(prefs.getString(_kUpdateCheckMode)),
      appLockEnabled: prefs.getBool(_kAppLockEnabled) ?? false,
      screenshotPrivacy: prefs.getBool(_kScreenshotPrivacy) ?? false,
      wrapUpEnabled: prefs.getBool(_kWrapUpEnabled) ?? true,
      hapticsEnabled: prefs.getBool(_kHapticsEnabled) ?? true,
      habitSort: _decodeHabitSort(prefs.getString(_kHabitSort)),
      lastUpdateCheckAt: prefs.getInt(_kLastUpdateCheckAt) == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              prefs.getInt(_kLastUpdateCheckAt)!,
              isUtc: true,
            ),
    );
  }

  void setThemeMode(AppThemeMode mode) => _update(
    (s) => s.copyWith(themeMode: mode),
    (p, s) => p.setString(_kThemeMode, s.themeMode.name),
  );

  void setMotionMode(AppMotionMode mode) => _update(
    (s) => s.copyWith(motionMode: mode),
    (p, s) => p.setString(_kMotionMode, s.motionMode.name),
  );

  void setDynamicColor(bool enabled) => _update(
    (s) => s.copyWith(dynamicColor: enabled),
    (p, s) => p.setBool(_kDynamicColor, s.dynamicColor),
  );

  void setDefaultReminderMinutes(int? minutes) => _update(
    (s) => minutes == null
        ? s.clearDefaultReminder()
        : s.copyWith(defaultReminderMinutes: minutes),
    (p, s) => s.defaultReminderMinutes == null
        ? p.remove(_kDefaultReminderMinutes)
        : p.setInt(_kDefaultReminderMinutes, s.defaultReminderMinutes!),
  );

  /// Explicitly sets the calendar week start. Passing [monday] false means
  /// Sunday; an unset preference follows the active locale.
  void setWeekStartsOnMonday(bool monday) => _update(
    (s) => s.copyWith(weekStartsOnMonday: monday),
    (p, s) => p.setBool(_kWeekStartsOnMonday, s.weekStartsOnMonday!),
  );

  /// Sets the UI language override; null clears it (follow system).
  void setLocaleCode(String? code) => _update(
    (s) => code == null ? s.clearLocale() : s.copyWith(localeCode: code),
    (p, s) => s.localeCode == null
        ? p.remove(_kLocaleCode)
        : p.setString(_kLocaleCode, s.localeCode!),
  );

  void setSyncEnabled(bool enabled) => _update(
    (s) => s.copyWith(syncEnabled: enabled),
    (p, s) => p.setBool(_kSyncEnabled, s.syncEnabled),
  );

  /// Sets the sync folder handle; null clears it (and disables sync).
  void setSyncFolderHandle(String? handle) => _update(
    (s) => handle == null
        ? s.clearSyncFolder()
        : s.copyWith(syncFolderHandle: handle),
    (p, s) => s.syncFolderHandle == null
        ? p.remove(_kSyncFolderHandle)
        : p.setString(_kSyncFolderHandle, s.syncFolderHandle!),
  );

  /// Dismisses first-run onboarding (or re-opens it with false).
  void setOnboardingComplete(bool complete) => _update(
    (s) => s.copyWith(onboardingComplete: complete),
    (p, s) => p.setBool(_kOnboardingComplete, s.onboardingComplete),
  );

  void setUpdateCheckMode(UpdateCheckMode mode) => _update(
    (s) => s.copyWith(updateCheckMode: mode),
    (p, s) => p.setString(_kUpdateCheckMode, s.updateCheckMode.name),
  );

  void setAppLockEnabled(bool enabled) => _update(
    (s) => s.copyWith(appLockEnabled: enabled),
    (p, s) => p.setBool(_kAppLockEnabled, s.appLockEnabled),
  );

  void setScreenshotPrivacy(bool enabled) => _update(
    (s) => s.copyWith(screenshotPrivacy: enabled),
    (p, s) => p.setBool(_kScreenshotPrivacy, s.screenshotPrivacy),
  );

  /// Turns the evening wrap-up ritual on or off.
  void setWrapUpEnabled(bool enabled) => _update(
    (s) => s.copyWith(wrapUpEnabled: enabled),
    (p, s) => p.setBool(_kWrapUpEnabled, s.wrapUpEnabled),
  );

  /// Turns haptic feedback on or off (independent of the motion setting).
  void setHapticsEnabled(bool enabled) => _update(
    (s) => s.copyWith(hapticsEnabled: enabled),
    (p, s) => p.setBool(_kHapticsEnabled, s.hapticsEnabled),
  );

  /// Sets how habit lists are ordered; survives restarts.
  void setHabitSort(HabitSort sort) => _update(
    (s) => s.copyWith(habitSort: sort),
    (p, s) => p.setString(_kHabitSort, s.habitSort.name),
  );

  void recordUpdateCheck(DateTime at) => _update(
    (s) => s.copyWith(lastUpdateCheckAt: at.toUtc()),
    (p, s) => p.setInt(
      _kLastUpdateCheckAt,
      s.lastUpdateCheckAt!.millisecondsSinceEpoch,
    ),
  );

  void _update(
    AppSettings Function(AppSettings) transform,
    Future<bool> Function(SharedPreferences, AppSettings) persist,
  ) {
    final current = state.value;
    final prefs = _prefs;
    if (current == null || prefs == null) return;
    final next = transform(current);
    if (next == current) return;
    state = AsyncData(next);
    persist(prefs, next);
  }

  static UpdateCheckMode _decodeUpdateMode(String? name) {
    // Modes removed in v0.14: manual maps to off (no auto-check), while the
    // old periodic modes map to startup (auto-check still enabled).
    return switch (name) {
      'off' || 'manual' => UpdateCheckMode.off,
      'startup' || 'daily' || 'weekly' => UpdateCheckMode.startup,
      _ => UpdateCheckMode.startup,
    };
  }

  static AppThemeMode _decodeTheme(String? name) {
    return AppThemeMode.values.firstWhere(
      (m) => m.name == name,
      orElse: () => AppThemeMode.system,
    );
  }

  static AppMotionMode _decodeMotion(String? name) {
    return AppMotionMode.values.firstWhere(
      (m) => m.name == name,
      orElse: () => AppMotionMode.expressive,
    );
  }

  static HabitSort _decodeHabitSort(String? name) {
    return HabitSort.values.firstWhere(
      (s) => s.name == name,
      orElse: () => HabitSort.manual,
    );
  }
}

/// Convenience accessor: current settings, or defaults while loading.
@Riverpod(keepAlive: true)
AppSettings currentSettings(Ref ref) {
  return ref.watch(appSettingsProvider).loggedValue ?? const AppSettings();
}
