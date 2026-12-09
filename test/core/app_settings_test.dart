import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/core/settings/app_settings.dart';
import 'package:nowpill/core/settings/app_settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// `AppSettings.wrapUpEnabled` is the evening wrap-up opt-out: pure value
/// behavior plus its shared-preferences round trip.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<ProviderContainer> loadContainer() async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(appSettingsProvider.future);
    return container;
  }

  test('wrapUpEnabled defaults to true', () {
    expect(const AppSettings().wrapUpEnabled, isTrue);
  });

  test('copyWith toggles the wrap-up without disturbing other fields', () {
    const settings = AppSettings(
      themeMode: AppThemeMode.dark,
      appLockEnabled: true,
    );

    final off = settings.copyWith(wrapUpEnabled: false);
    expect(off.wrapUpEnabled, isFalse);
    expect(off.themeMode, AppThemeMode.dark);
    expect(off.appLockEnabled, isTrue);

    // A no-op copy keeps the current value.
    expect(settings.copyWith().wrapUpEnabled, isTrue);
  });

  test('equality and hashCode include wrapUpEnabled', () {
    const on = AppSettings();
    const off = AppSettings(wrapUpEnabled: false);

    expect(on, isNot(off));
    expect(on.hashCode, isNot(off.hashCode));
    expect(on, const AppSettings());
  });

  test('the wrap-up preference persists and reloads', () async {
    final container = await loadContainer();
    expect(container.read(currentSettingsProvider).wrapUpEnabled, isTrue);

    container.read(appSettingsProvider.notifier).setWrapUpEnabled(false);
    expect(container.read(currentSettingsProvider).wrapUpEnabled, isFalse);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('settings.wrapUpEnabled'), isFalse);

    final reloaded = ProviderContainer();
    addTearDown(reloaded.dispose);
    await reloaded.read(appSettingsProvider.future);
    expect(reloaded.read(currentSettingsProvider).wrapUpEnabled, isFalse);
  });

  test('an explicitly stored value wins over the default', () async {
    SharedPreferences.setMockInitialValues({'settings.wrapUpEnabled': false});

    final container = await loadContainer();
    expect(container.read(currentSettingsProvider).wrapUpEnabled, isFalse);
  });
}
