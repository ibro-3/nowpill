import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:screen_guard/screen_guard.dart';

/// Whether the current platform can block OS-level screen capture.
///
/// Android uses FLAG_SECURE (true block). iOS cannot fully disable the
/// screenshot API, but the secure-layer trick blurs content during capture.
/// Desktop/web have no equivalent, so those platforms rely on the Flutter-side
/// privacy shield widget instead.
bool get isScreenCaptureBlockingSupported =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Abstraction so the gate can be widget-tested without touching native code.
abstract class ScreenPrivacy {
  bool get isBlocking;
  bool get isBlockingSupported;

  Future<void> setBlocking(bool enabled);
}

class SystemScreenPrivacy implements ScreenPrivacy {
  bool _blocking = false;

  @override
  bool get isBlocking => _blocking;

  @override
  bool get isBlockingSupported => isScreenCaptureBlockingSupported;

  @override
  Future<void> setBlocking(bool enabled) async {
    if (!isBlockingSupported || _blocking == enabled) return;
    try {
      if (enabled) {
        await ScreenGuard.enable();
      } else {
        await ScreenGuard.disable();
      }
      _blocking = enabled;
    } on MissingPluginException catch (_) {
      // Plugin not registered (e.g. a desktop build): keep the setting honest.
      _blocking = false;
    } catch (_) {
      _blocking = false;
    }
  }
}

final screenPrivacyProvider = Provider<ScreenPrivacy>((ref) {
  return SystemScreenPrivacy();
});
