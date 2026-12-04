import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nowpill/core/platform/device_lock.dart';
import 'package:nowpill/core/platform/screen_privacy.dart';
import 'package:nowpill/features/lock/lock_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_localizations.dart';

class FakeDeviceLock implements DeviceLock {
  DeviceLockAvailability availabilityResult = DeviceLockAvailability.available;
  DeviceLockResult nextResult = DeviceLockResult.success;
  int authenticateCalls = 0;

  @override
  Future<DeviceLockAvailability> availability() async => availabilityResult;

  @override
  Future<DeviceLockResult> authenticate({required String reason}) async {
    authenticateCalls++;
    return nextResult;
  }
}

class FakeScreenPrivacy implements ScreenPrivacy {
  final calls = <bool>[];
  bool _blocking = false;

  @override
  bool get isBlocking => _blocking;

  @override
  bool get isBlockingSupported => true;

  @override
  Future<void> setBlocking(bool enabled) async {
    calls.add(enabled);
    _blocking = enabled;
  }
}

void main() {
  late FakeDeviceLock lock;
  late FakeScreenPrivacy privacy;

  setUp(() {
    lock = FakeDeviceLock();
    privacy = FakeScreenPrivacy();
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
    });
  });

  Widget wrap(Widget child) {
    return ProviderScope(
      overrides: [
        deviceLockProvider.overrideWithValue(lock),
        screenPrivacyProvider.overrideWithValue(privacy),
      ],
      child: MaterialApp(
        localizationsDelegates: testLocalizationsDelegates,
        supportedLocales: testSupportedLocales,
        home: M3ETheme(data: M3EThemeData.light(), child: child),
      ),
    );
  }

  Future<void> pumpGate(WidgetTester tester, {required Widget child}) async {
    await tester.pumpWidget(wrap(LockGate(child: child)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('a successful unlock reveals the app', (tester) async {
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
      'settings.appLockEnabled': true,
    });
    lock.nextResult = DeviceLockResult.success;
    await pumpGate(tester, child: const Text('app-content'));

    expect(find.text('Unlock NowPill'), findsNothing);
    expect(find.text('app-content'), findsOneWidget);
    expect(lock.authenticateCalls, 1);
  });

  testWidgets('a cancelled attempt keeps the lock screen up and can retry', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
      'settings.appLockEnabled': true,
    });
    lock.nextResult = DeviceLockResult.cancelled;
    await pumpGate(tester, child: const Text('app-content'));

    expect(find.text('Unlock NowPill'), findsOneWidget);
    expect(find.text('Unlock was cancelled.'), findsOneWidget);
    expect(find.text('app-content'), findsNothing);

    lock.nextResult = DeviceLockResult.success;
    await tester.tap(find.byKey(const ValueKey('unlock-button')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('app-content'), findsOneWidget);
  });

  testWidgets('backgrounding re-locks a previously unlocked app', (
    tester,
  ) async {
    lock.nextResult = DeviceLockResult.success;
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
      'settings.appLockEnabled': true,
    });
    await pumpGate(tester, child: const Text('app-content'));
    expect(find.text('app-content'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    // The scheduler stops drawing frames while paused; inactive lets the test
    // inspect the tree without triggering a resume/unlock.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.text('Unlock NowPill'), findsOneWidget);

    lock.nextResult = DeviceLockResult.cancelled;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Unlock NowPill'), findsOneWidget);

    lock.nextResult = DeviceLockResult.success;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets(
    'a restored lock preference is cleared when no device lock exists',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'settings.onboardingComplete': true,
        'settings.appLockEnabled': true,
      });
      lock.availabilityResult = DeviceLockAvailability.noDeviceLock;
      await pumpGate(tester, child: const Text('app-content'));

      expect(find.text('app-content'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('settings.appLockEnabled'), isFalse);
      expect(lock.authenticateCalls, 0);
    },
  );

  testWidgets('screenshot privacy applies native blocking when enabled', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'settings.onboardingComplete': true,
      'settings.screenshotPrivacy': true,
    });
    await pumpGate(tester, child: const Text('app-content'));

    expect(privacy.calls, contains(true));
    expect(privacy.isBlocking, isTrue);
  });

  testWidgets(
    're-locking on resume with no device lock releases the user, not stuck',
    (tester) async {
      // Cold start succeeds with a device lock...
      lock.availabilityResult = DeviceLockAvailability.available;
      lock.nextResult = DeviceLockResult.success;
      await pumpGate(tester, child: const Text('app-content'));
      expect(find.text('app-content'), findsOneWidget);

      // ...then the user removes their device unlock method and returns.
      lock.availabilityResult = DeviceLockAvailability.noDeviceLock;
      lock.nextResult = DeviceLockResult.unavailable;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 300));

      // App lock is disabled and content is revealed — not stuck on the lock.
      expect(find.text('app-content'), findsOneWidget);
      expect(find.text('Unlock NowPill'), findsNothing);
    },
  );
}
