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

/// The window last night's sleep is measured over: yesterday 18:00 to [now].
///
/// A night starts the evening before, so a calendar-day window would drop the
/// stages before midnight (the plugin's Android reader drops stages that start
/// before the window).
({DateTime start, DateTime end}) healthSleepWindow(DateTime now) {
  final start = DateTime(now.year, now.month, now.day - 1, 18);
  return (start: start, end: now);
}

/// How many milliseconds [from]..[to] covers inside [start]..[end], or 0 when
/// they do not overlap.
///
/// Health points can straddle a window edge (a sleep stage that starts before
/// it, a workout that crosses midnight), so their full duration is not the
/// part that belongs to the window.
double clippedDurationMs(
  DateTime from,
  DateTime to, {
  required DateTime start,
  required DateTime end,
}) {
  final clippedStart = from.isBefore(start) ? start : from;
  final clippedEnd = to.isAfter(end) ? end : to;
  final ms = clippedEnd.difference(clippedStart).inMilliseconds;
  return ms > 0 ? ms.toDouble() : 0;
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

  /// The total for [metric] in its window (today, or last night for sleep),
  /// or null when unavailable.
  Future<double?> readToday(HealthMetric metric);
}

/// The `health` plugin data type behind [metric].
HealthDataType healthTypeFor(HealthMetric metric) => switch (metric) {
  HealthMetric.steps => HealthDataType.STEPS,
  HealthMetric.activeCalories => HealthDataType.ACTIVE_ENERGY_BURNED,
  HealthMetric.sleep => HealthDataType.SLEEP_ASLEEP,
  HealthMetric.workoutMinutes => HealthDataType.WORKOUT,
  HealthMetric.distance => HealthDataType.DISTANCE_DELTA,
};

/// Converts a raw plugin total for [metric] into the unit its editor label
/// uses.
///
/// Sleep and workout time are raw durations in milliseconds, distance in
/// metres; steps and active calories are already in their display unit.
double normalizeHealthValue(HealthMetric metric, double raw) =>
    switch (metric) {
      HealthMetric.sleep => raw / Duration.millisecondsPerHour,
      HealthMetric.workoutMinutes => raw / Duration.millisecondsPerMinute,
      HealthMetric.distance => raw / 1000,
      HealthMetric.steps || HealthMetric.activeCalories => raw,
    };

/// The real implementation over the `health` plugin. Supported on Android
/// (Health Connect) and iOS (HealthKit) only; other platforms report
/// unsupported and all reads return null.
class PluginHealthService implements HealthService {
  PluginHealthService({Health? health}) : _health = health ?? Health();

  final Health _health;
  bool _configured = false;

  /// Every plugin type the app reads, derived from the one [healthTypeFor]
  /// mapping so a new metric cannot be added to the enum but forgotten here.
  static final List<HealthDataType> _types = [
    for (final metric in HealthMetric.values) healthTypeFor(metric),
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
        permissions: List.filled(_types.length, HealthDataAccess.READ),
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
        permissions: List.filled(_types.length, HealthDataAccess.READ),
      );
    } catch (_) {
      return false;
    }
  }

  @override
  Future<double?> readToday(HealthMetric metric) async {
    if (!_platformSupported) return null;
    final now = DateTime.now();
    // Sleep spans midnight, so it gets its own window; everything else is
    // today's calendar day.
    final window = metric == HealthMetric.sleep
        ? healthSleepWindow(now)
        : healthDayWindow(now);
    final start = window.start;
    final end = window.end;
    try {
      await _configure();
      if (metric == HealthMetric.steps) {
        return (await _health.getTotalStepsInInterval(start, end)).toDouble();
      }
      final points = await _health.getHealthDataFromTypes(
        types: [healthTypeFor(metric)],
        startTime: start,
        endTime: end,
      );
      var total = 0.0;
      for (final point in points) {
        final value = point.value;
        total += switch (metric) {
          // Sleep stages and workouts are time ranges: the raw total is the
          // part of their duration that falls inside the window.
          HealthMetric.sleep ||
          HealthMetric.workoutMinutes => clippedDurationMs(
            point.dateFrom,
            point.dateTo,
            start: start,
            end: end,
          ),
          // Everything else is a numeric sample in the metric's raw unit.
          _ =>
            value is NumericHealthValue ? value.numericValue.toDouble() : 0.0,
        };
      }
      return normalizeHealthValue(metric, total);
    } catch (_) {
      return null;
    }
  }
}
