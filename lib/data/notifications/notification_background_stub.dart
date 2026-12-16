import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Stub for the notification background handler on hosts without OS-level
/// background scheduling (tests, desktop). The real implementation lives in
/// `notification_background_native.dart` (Android/iOS) — keeping dart:ffi out
/// of non-native builds.
@pragma('vm:entry-point')
void notificationBackgroundHandler(NotificationResponse response) {
  // No-op off Android/iOS.
}
