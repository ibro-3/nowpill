import 'package:flutter/foundation.dart';
import 'package:health/health.dart';

import '../../domain/date_utils.dart';
import '../../domain/enums.dart';

/// The local-calendar day window queried for [now]'s health totals.
///
/// Calendar arithmetic, not `start + Duration(days: 1)`: on a DST day the
/// latter is 24 hours and misses or overlaps an hour of the day.
({DateTime start, DateTime end}) healthDayWindow(DateTime now) {
  final start = DateTime(now.year, now.month, now.day);
  return (start: start, end: nextDay(start));
}

/// Reads health data from the platform's own store (Health Connect on
/// Android, HealthKit on iOS). Data is read on-device only and never leaves
/// it. Implementations must be safe to call on unsupported platforms.
abstract class HealthService {
  /// Whether this platform has a health store the app can query.
  Future<bool> get isSupported;

  /// Whether read access for the metrics NowPill uses is already granted.
  Future<bool> hasReadAccess();

  /// Asks for read access. Returns whether it was granted.
  Future<bool> requestReadAccess();

  /// Today's total for [metric], or null when unavailable.
  Future<double?> readToday(HealthMetric metric);
}

/// The real implementation over the `health` plugin. Supported on Android
/// (Health Connect) and iOS (HealthKit) only; other platforms report
/// unsupported and all reads return null.
class PluginHealthService implements HealthService {
  PluginHealthService({Health? health}) : _health = health ?? Health();

  final Health _health;
  bool _configured = false;

  static const List<HealthDataType> _types = [
    HealthDataType.STEPS,
    HealthDataType.ACTIVE_ENERGY_BURNED,
  ];

  bool get _platformSupported =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> _configure() async {
    if (_configured) return;
    await _health.configure();
    _configured = true;
  }

  @override
  Future<bool> get isSupported async {
    if (!_platformSupported) return false;
    try {
      await _configure();
      if (defaultTargetPlatform == TargetPlatform.android) {
        return await _health.isHealthConnectAvailable();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> hasReadAccess() async {
    if (!_platformSupported) return false;
    try {
      await _configure();
      final granted = await _health.hasPermissions(
        _types,
        permissions: const [HealthDataAccess.READ, HealthDataAccess.READ],
      );
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestReadAccess() async {
    if (!_platformSupported) return false;
    try {
      await _configure();
      return await _health.requestAuthorization(
        _types,
        permissions: const [HealthDataAccess.READ, HealthDataAccess.READ],
      );
    } catch (_) {
      return false;
    }
  }

  @override
  Future<double?> readToday(HealthMetric metric) async {
    if (!_platformSupported) return null;
    final window = healthDayWindow(DateTime.now());
    final start = window.start;
    final end = window.end;
    try {
      await _configure();
      switch (metric) {
        case HealthMetric.steps:
          return (await _health.getTotalStepsInInterval(start, end)).toDouble();
        case HealthMetric.activeCalories:
          final points = await _health.getHealthDataFromTypes(
            types: const [HealthDataType.ACTIVE_ENERGY_BURNED],
            startTime: start,
            endTime: end,
          );
          var total = 0.0;
          for (final point in points) {
            final value = point.value;
            if (value is NumericHealthValue) {
              total += value.numericValue.toDouble();
            }
          }
          return total;
      }
    } catch (_) {
      return null;
    }
  }
}
