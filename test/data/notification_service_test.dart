import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/notifications/notification_service.dart';

/// Counts initialization so the cancel paths can be checked to do it first.
class _RecordingService extends NotificationService {
  int initializations = 0;

  @override
  Future<void> initialize() async {
    initializations++;
    await super.initialize();
  }
}

/// The background isolate builds a fresh service and cancels the timer ids
/// with no earlier call: cancel itself must initialize the plugin, or the
/// ongoing notification (and the target alarm) are silently left behind.
void main() {
  test('cancel initializes the plugin first', () async {
    final service = _RecordingService();

    await service.cancel(1);

    expect(service.initializations, 1);
  });

  test('cancelAll initializes the plugin first', () async {
    final service = _RecordingService();

    await service.cancelAll();

    expect(service.initializations, 1);
  });
}
