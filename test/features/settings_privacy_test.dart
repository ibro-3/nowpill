import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/platform/device_lock.dart';
import 'package:nowpill/core/platform/screen_privacy.dart';
import 'package:nowpill/features/settings/privacy_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_localizations.dart';

class _FakeDeviceLock implements DeviceLock {
  _FakeDeviceLock(this.availabilityResult);

  final DeviceLockAvailability availabilityResult;

  @override
  Future<DeviceLockAvailability> availability() async => availabilityResult;

  @override
  Future<DeviceLockResult> authenticate({required String reason}) async =>
      DeviceLockResult.success;
}

class _FakeScreenPrivacy implements ScreenPrivacy {
  @override
  bool get isBlocking => false;

  @override
  bool get isBlockingSupported => true;

  @override
  Future<void> setBlocking(bool enabled) async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
    });
  });

  Future<void> pumpCard(
    WidgetTester tester, {
    required DeviceLockAvailability availability,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceLockProvider.overrideWithValue(_FakeDeviceLock(availability)),
          screenPrivacyProvider.overrideWithValue(_FakeScreenPrivacy()),
        ],
        child: MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Builder(
            builder: (context) => M3ETheme(
              data: M3EThemeData.light(),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: PrivacyCard(theme: M3EThemeData.light()),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('screenshot switch persists independently', (tester) async {
    await pumpCard(tester, availability: DeviceLockAvailability.available);

    // PrivacyCard renders app-lock first, screenshot blocking second.
    final screenshotSwitch = find.byType(M3ESwitch).at(1);
    expect(screenshotSwitch, findsOneWidget);
    await tester.tap(screenshotSwitch);
    await tester.pump(const Duration(milliseconds: 100));

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('settings.screenshotPrivacy'), isTrue);
    expect(prefs.getBool('settings.appLockEnabled'), isNull);
  });

  testWidgets('no duplicate app-lock or block-screenshots entries', (
    tester,
  ) async {
    await pumpCard(tester, availability: DeviceLockAvailability.available);

    expect(find.text('App lock'), findsOneWidget);
    expect(find.text('Block screenshots'), findsOneWidget);
    // two independent switches only — no duplicate rows
    expect(find.byType(M3ESwitch), findsNWidgets(2));
  });

  testWidgets('no device lock disables the app-lock switch with a reason', (
    tester,
  ) async {
    await pumpCard(tester, availability: DeviceLockAvailability.noDeviceLock);

    expect(
      find.text(
        'No device lock is set up. Add a PIN or pattern in system settings first.',
      ),
      findsWidgets,
    );
    final lockSwitch = find.byType(M3ESwitch).first;
    expect(lockSwitch, findsOneWidget);
    await tester.tap(lockSwitch);
    await tester.pump(const Duration(milliseconds: 100));

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('settings.appLockEnabled'), isNull);
  });
}
