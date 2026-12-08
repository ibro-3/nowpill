import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/core/settings/app_settings.dart';
import 'package:nowpill/core/settings/app_settings_provider.dart';
import 'package:nowpill/domain/update_checker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<ProviderContainer> loadContainer() async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    // Wait for the async prefs load to complete.
    await container.read(appSettingsProvider.future);
    return container;
  }

  test('defaults: no reminder, week start follows locale', () async {
    final container = await loadContainer();
    final settings = container.read(currentSettingsProvider);
    expect(settings.defaultReminderMinutes, isNull);
    expect(settings.weekStartsOnMonday, isNull);
    expect(settings.motionMode, AppMotionMode.expressive);
  });

  test(
    'onboarding starts incomplete and the dismissed flag persists',
    () async {
      final container = await loadContainer();
      expect(
        container.read(currentSettingsProvider).onboardingComplete,
        isFalse,
      );

      container.read(appSettingsProvider.notifier).setOnboardingComplete(true);
      expect(
        container.read(currentSettingsProvider).onboardingComplete,
        isTrue,
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('settings.onboardingComplete'), isTrue);

      final reloaded = ProviderContainer();
      addTearDown(reloaded.dispose);
      await reloaded.read(appSettingsProvider.future);
      expect(reloaded.read(currentSettingsProvider).onboardingComplete, isTrue);
    },
  );

  test('default reminder persists and reloads', () async {
    final container = await loadContainer();
    container.read(appSettingsProvider.notifier).setDefaultReminderMinutes(540);
    expect(container.read(currentSettingsProvider).defaultReminderMinutes, 540);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('settings.defaultReminderMinutes'), 540);

    // A fresh container reads the persisted value.
    final reloaded = ProviderContainer();
    addTearDown(reloaded.dispose);
    await reloaded.read(appSettingsProvider.future);
    expect(reloaded.read(currentSettingsProvider).defaultReminderMinutes, 540);
  });

  test('clearing the default reminder removes the key', () async {
    final container = await loadContainer();
    final notifier = container.read(appSettingsProvider.notifier);
    notifier.setDefaultReminderMinutes(540);
    notifier.setDefaultReminderMinutes(null);
    expect(
      container.read(currentSettingsProvider).defaultReminderMinutes,
      isNull,
    );

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('settings.defaultReminderMinutes'), isFalse);
  });

  test('briefing minutes persist, reload, and clear independently', () async {
    final container = await loadContainer();
    final notifier = container.read(appSettingsProvider.notifier);
    expect(
      container.read(currentSettingsProvider).briefingMorningMinute,
      isNull,
    );
    expect(
      container.read(currentSettingsProvider).briefingEveningMinute,
      isNull,
    );

    notifier.setBriefingMorningMinute(8 * 60);
    notifier.setBriefingEveningMinute(20 * 60);
    expect(container.read(currentSettingsProvider).briefingMorningMinute, 480);
    expect(container.read(currentSettingsProvider).briefingEveningMinute, 1200);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('settings.briefingMorningMinute'), 480);
    expect(prefs.getInt('settings.briefingEveningMinute'), 1200);

    final reloaded = ProviderContainer();
    addTearDown(reloaded.dispose);
    await reloaded.read(appSettingsProvider.future);
    expect(reloaded.read(currentSettingsProvider).briefingMorningMinute, 480);
    expect(reloaded.read(currentSettingsProvider).briefingEveningMinute, 1200);

    reloaded.read(appSettingsProvider.notifier).setBriefingMorningMinute(null);
    expect(
      reloaded.read(currentSettingsProvider).briefingMorningMinute,
      isNull,
    );
    expect(reloaded.read(currentSettingsProvider).briefingEveningMinute, 1200);
    expect(prefs.containsKey('settings.briefingMorningMinute'), isFalse);
    expect(prefs.getInt('settings.briefingEveningMinute'), 1200);
  });

  test('week start persists and reloads', () async {
    final container = await loadContainer();
    container.read(appSettingsProvider.notifier).setWeekStartsOnMonday(false);
    expect(container.read(currentSettingsProvider).weekStartsOnMonday, isFalse);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('settings.weekStartsOnMonday'), isFalse);

    final reloaded = ProviderContainer();
    addTearDown(reloaded.dispose);
    await reloaded.read(appSettingsProvider.future);
    expect(reloaded.read(currentSettingsProvider).weekStartsOnMonday, isFalse);
  });

  test('app lock and screenshot privacy persist independently', () async {
    final container = await loadContainer();
    final notifier = container.read(appSettingsProvider.notifier);
    expect(container.read(currentSettingsProvider).appLockEnabled, isFalse);
    expect(container.read(currentSettingsProvider).screenshotPrivacy, isFalse);

    notifier.setAppLockEnabled(true);
    expect(container.read(currentSettingsProvider).appLockEnabled, isTrue);
    expect(container.read(currentSettingsProvider).screenshotPrivacy, isFalse);

    notifier.setScreenshotPrivacy(true);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('settings.appLockEnabled'), isTrue);
    expect(prefs.getBool('settings.screenshotPrivacy'), isTrue);

    final reloaded = ProviderContainer();
    addTearDown(reloaded.dispose);
    await reloaded.read(appSettingsProvider.future);
    expect(reloaded.read(currentSettingsProvider).appLockEnabled, isTrue);
    expect(reloaded.read(currentSettingsProvider).screenshotPrivacy, isTrue);
  });

  test(
    'copyWith preserves nullable reminder; clearDefaultReminder nulls it',
    () {
      const s = AppSettings(
        defaultReminderMinutes: 480,
        appLockEnabled: true,
        screenshotPrivacy: true,
      );
      expect(
        s.copyWith(themeMode: AppThemeMode.dark).defaultReminderMinutes,
        480,
      );
      expect(s.clearDefaultReminder().defaultReminderMinutes, isNull);
      expect(s.clearDefaultReminder().themeMode, AppThemeMode.system);
      expect(s.clearLocale().appLockEnabled, isTrue);
      expect(s.clearSyncFolder().screenshotPrivacy, isTrue);
    },
  );
  test('legacy update modes migrate to the on-launch/off pair', () async {
    for (final entry in {
      'manual': UpdateCheckMode.off,
      'daily': UpdateCheckMode.startup,
      'weekly': UpdateCheckMode.startup,
      'off': UpdateCheckMode.off,
      'startup': UpdateCheckMode.startup,
    }.entries) {
      SharedPreferences.setMockInitialValues({
        'settings.updateCheckMode': entry.key,
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(appSettingsProvider.future);
      expect(
        container.read(currentSettingsProvider).updateCheckMode,
        entry.value,
        reason: 'legacy mode ${entry.key}',
      );
    }
  });
}
