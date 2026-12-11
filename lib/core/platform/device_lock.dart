import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

/// Whether the device can perform a local ("unlock the phone") authentication.
enum DeviceLockAvailability {
  /// Biometrics or a device credential (PIN/pattern/password) can be used.
  available,

  /// The platform supports local auth but no secure lock is configured.
  noDeviceLock,

  /// This platform has no local-auth implementation (web, or a desktop OS
  /// without one).
  unsupported,
}

/// `local_auth` ships implementations for mobile, macOS and Windows only.
/// Checking up front keeps unsupported builds free of MissingPluginException
/// noise.
bool get isDeviceLockPlatformSupported =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.windows);

/// Typed outcome of an unlock attempt, so the lock screen can show a useful
/// message instead of guessing at platform error strings.
enum DeviceLockResult { success, cancelled, lockedOut, unavailable, failed }

/// Abstraction over the OS device-unlock flow. Injected so the lock gate can be
/// widget-tested with a fake and so unsupported platforms can degrade cleanly.
abstract class DeviceLock {
  Future<DeviceLockAvailability> availability();

  Future<DeviceLockResult> authenticate({required String reason});
}

/// Real implementation backed by the first-party `local_auth` plugin.
///
/// `biometricOnly` is deliberately false: a device credential (PIN, pattern or
/// password) is an equally valid "device lock method" and keeps the app usable
/// on devices without biometrics.
class SystemDeviceLock implements DeviceLock {
  SystemDeviceLock({LocalAuthentication? auth})
    : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<DeviceLockAvailability> availability() async {
    // local_auth has no web implementation; asking would throw a
    // MissingPluginException there.
    if (!isDeviceLockPlatformSupported) {
      return DeviceLockAvailability.unsupported;
    }
    try {
      final canCheck = await _auth.canCheckBiometrics;
      final supported = await _auth.isDeviceSupported();
      if (!canCheck && !supported) return DeviceLockAvailability.noDeviceLock;
      return DeviceLockAvailability.available;
    } on LocalAuthException catch (_) {
      return DeviceLockAvailability.unsupported;
    } catch (_) {
      return DeviceLockAvailability.unsupported;
    }
  }

  @override
  Future<DeviceLockResult> authenticate({required String reason}) async {
    if (!isDeviceLockPlatformSupported) return DeviceLockResult.unavailable;
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
      return ok ? DeviceLockResult.success : DeviceLockResult.failed;
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        LocalAuthExceptionCode.userCanceled => DeviceLockResult.cancelled,
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout => DeviceLockResult.lockedOut,
        LocalAuthExceptionCode.noBiometricHardware ||
        LocalAuthExceptionCode.noBiometricsEnrolled ||
        LocalAuthExceptionCode.noCredentialsSet ||
        LocalAuthExceptionCode.uiUnavailable => DeviceLockResult.unavailable,
        _ => DeviceLockResult.failed,
      };
    } catch (_) {
      return DeviceLockResult.failed;
    }
  }
}

final deviceLockProvider = Provider<DeviceLock>((ref) {
  return SystemDeviceLock();
});

/// Cached capability check used by the Privacy settings section to disable the
/// app-lock switch with an explanation instead of letting it fail at unlock.
final deviceLockAvailabilityProvider = FutureProvider<DeviceLockAvailability>((
  ref,
) async {
  return ref.watch(deviceLockProvider).availability();
});
