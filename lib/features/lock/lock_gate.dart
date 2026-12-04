import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/device_lock.dart';
import '../../core/platform/screen_privacy.dart';
import '../../core/settings/app_settings_provider.dart';
import '../../l10n/generated/app_localizations.dart';
import 'lock_screen.dart';
import 'privacy_shield.dart';

/// Incremented by Settings → Privacy → "Lock now". The gate listens and locks
/// immediately without needing a reference to the widget tree.
class LockRequests extends Notifier<int> {
  @override
  int build() => 0;

  void request() => state++;
}

final lockRequestProvider = NotifierProvider<LockRequests, int>(
  LockRequests.new,
);

/// Wraps the routed app and replaces it with a lock screen when app lock is on.
///
/// Locking happens on cold start (the gate is only built after preferences load)
/// and whenever the app is backgrounded. Unlocking uses the device's own lock
/// method through [DeviceLock], never an in-app passcode.
class LockGate extends ConsumerStatefulWidget {
  const LockGate({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate>
    with WidgetsBindingObserver {
  bool _locked = false;
  bool _authenticating = false;
  DeviceLockResult? _lastResult;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final settings = ref.read(currentSettingsProvider);
    _locked = settings.appLockEnabled;
    unawaited(
      ref.read(screenPrivacyProvider).setBlocking(settings.screenshotPrivacy),
    );

    if (_locked) unawaited(_verifyAndUnlock());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// A lock preference restored from another device cannot be honored here if
  /// this device has no lock configured. Turn it off rather than stranding the
  /// user behind a prompt that can never succeed.
  Future<void> _verifyAndUnlock() async {
    final availability = await _safeAvailability();
    if (!mounted) return;
    if (availability != DeviceLockAvailability.available) {
      _releaseFromLock();
      return;
    }
    await _unlock();
  }

  /// Reads device-lock availability, treating any platform error as "no usable
  /// unlock method" rather than letting it propagate and strand the user.
  Future<DeviceLockAvailability> _safeAvailability() async {
    try {
      return await ref.read(deviceLockProvider).availability();
    } catch (_) {
      return DeviceLockAvailability.unsupported;
    }
  }

  /// Turns app lock off and reveals the app. Used when this device has no
  /// usable unlock method, so the user can never be stranded on the lock
  /// screen (and cannot reach Settings to turn it off manually).
  void _releaseFromLock() {
    if (!mounted) return;
    ref.read(appSettingsProvider.notifier).setAppLockEnabled(false);
    setState(() {
      _locked = false;
      _lastResult = null;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        if (ref.read(currentSettingsProvider).appLockEnabled) {
          setState(() {
            _locked = true;
            _lastResult = null;
          });
        }
      case AppLifecycleState.resumed:
        if (_locked &&
            !_authenticating &&
            ref.read(currentSettingsProvider).appLockEnabled) {
          unawaited(_verifyAndUnlock());
        }
      case AppLifecycleState.inactive:
      // The system auth dialog puts the app in this state; do nothing so the
      // in-flight prompt is not duplicated.
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _unlock() async {
    if (_authenticating) return;
    _authenticating = true;
    if (mounted) setState(() {});
    // Let the lock screen paint before the system dialog covers it.
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (!mounted) {
      _authenticating = false;
      return;
    }
    final l10n = AppLocalizations.of(context);
    final DeviceLockResult result;
    try {
      result = await ref
          .read(deviceLockProvider)
          .authenticate(reason: l10n.lockReason);
    } catch (_) {
      // A platform error must not leave `_authenticating` stuck or the user
      // locked out; fall back to releasing the lock if no unlock method exists.
      _authenticating = false;
      if (!mounted) return;
      final availability = await _safeAvailability();
      if (!mounted) return;
      if (availability != DeviceLockAvailability.available) {
        _releaseFromLock();
      } else {
        setState(() => _lastResult = DeviceLockResult.unavailable);
      }
      return;
    }
    if (!mounted) {
      _authenticating = false;
      return;
    }
    _authenticating = false;
    if (result == DeviceLockResult.success) {
      setState(() {
        _locked = false;
        _lastResult = null;
      });
    } else if (result == DeviceLockResult.unavailable) {
      // `unavailable` means there is no usable unlock method on this device
      // (no credentials / no biometric / system dialog can't run). Do NOT rely
      // on `availability()` re-confirming — it can over-report `available`
      // (e.g. Android `isDeviceSupported` true while no PIN/biometric is set).
      // Release app lock rather than stranding the user on the lock screen.
      _releaseFromLock();
    } else {
      setState(() => _lastResult = result);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Riverpod requires listeners to be registered from build, not initState.
    ref.listen(currentSettingsProvider, (previous, next) {
      if (previous?.appLockEnabled != next.appLockEnabled) {
        if (next.appLockEnabled && !_locked) {
          setState(() => _locked = true);
          // Also covers a preference that appears after async prefs load.
          unawaited(_verifyAndUnlock());
        } else if (!next.appLockEnabled && _locked) {
          setState(() {
            _locked = false;
            _lastResult = null;
          });
        }
      }
      if (previous?.screenshotPrivacy != next.screenshotPrivacy) {
        unawaited(
          ref.read(screenPrivacyProvider).setBlocking(next.screenshotPrivacy),
        );
      }
    });

    ref.listen(lockRequestProvider, (_, request) {
      if (request > 0 &&
          ref.read(currentSettingsProvider).appLockEnabled &&
          !_locked) {
        setState(() {
          _locked = true;
          _lastResult = null;
        });
        unawaited(_unlock());
      }
    });

    final privacyEnabled = ref.watch(currentSettingsProvider).screenshotPrivacy;
    if (_locked) {
      return LockScreen(
        result: _lastResult,
        busy: _authenticating,
        onUnlock: _verifyAndUnlock,
      );
    }
    // Native blocking blocks screenshots on mobile; PrivacyShield adds an
    // opaque dark cover in the app switcher / task changer on every platform.
    if (privacyEnabled) {
      return PrivacyShield(child: widget.child);
    }
    return widget.child;
  }
}
