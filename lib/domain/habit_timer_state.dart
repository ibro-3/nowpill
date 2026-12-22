/// Persisted focus-timer state for one habit. Pure Dart, no Flutter imports:
/// the device-local session survives navigation and app kills through
/// `TimerSessionStore`, and the running math is a function of "now" so a
/// paused timer never drifts.
///
/// [dayKey] is the local calendar day the session started on (`yyyy-MM-dd`):
/// a timer that crosses midnight still logs its check-in on the start day.
/// [target] is the habit's goal as a duration and [accumulated] is the
/// elapsed time of earlier run segments; while [running], the current
/// segment counts from [startedAt].
class HabitTimerState {
  const HabitTimerState({
    required this.habitId,
    required this.dayKey,
    required this.target,
    required this.startedAt,
    this.accumulated = Duration.zero,
    this.running = false,
  });

  /// Restores a state written by [toJson]. Throws on malformed input; the
  /// store treats that as a corrupt entry.
  factory HabitTimerState.fromJson(Map<String, Object?> json) {
    return HabitTimerState(
      habitId: json['habitId']! as int,
      dayKey: json['dayKey']! as String,
      target: Duration(microseconds: json['target']! as int),
      startedAt: DateTime.parse(json['startedAt']! as String),
      accumulated: Duration(microseconds: json['accumulated']! as int),
      running: json['running']! as bool,
    );
  }

  final int habitId;

  /// Local calendar day of the session's start (`yyyy-MM-dd`).
  final String dayKey;

  /// Goal duration for this habit.
  final Duration target;

  /// When the current run segment began (meaningful only while running).
  final DateTime startedAt;

  /// Elapsed time of segments before the current one.
  final Duration accumulated;

  /// Whether the clock is currently ticking.
  final bool running;

  /// Total elapsed at [now]. A clock that jumps backwards never produces a
  /// negative value.
  Duration elapsedAt(DateTime now) {
    if (!running) return accumulated;
    final live = now.difference(startedAt);
    return accumulated + (live.isNegative ? Duration.zero : live);
  }

  /// Time left to reach [target] at [now], clamped at zero.
  Duration remainingAt(DateTime now) {
    final left = target - elapsedAt(now);
    return left.isNegative ? Duration.zero : left;
  }

  /// Whether the target has been reached at [now].
  bool finishedAt(DateTime now) => elapsedAt(now) >= target;

  /// Elapsed minutes at [now] for a check-in amount: rounded to the nearest
  /// minute, never below 1 (a started timer always logs something).
  double loggedMinutesAt(DateTime now) {
    final minutes =
        elapsedAt(now).inMicroseconds / Duration.microsecondsPerMinute;
    final rounded = minutes.round();
    return (rounded < 1 ? 1 : rounded).toDouble();
  }

  /// Freezes the clock at [now]; a no-op when already paused.
  HabitTimerState pauseAt(DateTime now) {
    if (!running) return this;
    return HabitTimerState(
      habitId: habitId,
      dayKey: dayKey,
      target: target,
      startedAt: startedAt,
      accumulated: elapsedAt(now),
      running: false,
    );
  }

  /// Restarts the clock at [now], keeping the accumulated elapsed time; a
  /// no-op when already running.
  HabitTimerState resumeAt(DateTime now) {
    if (running) return this;
    return HabitTimerState(
      habitId: habitId,
      dayKey: dayKey,
      target: target,
      startedAt: now,
      accumulated: accumulated,
      running: true,
    );
  }

  /// JSON-safe representation: durations as microseconds, the start as ISO
  /// 8601 so the local/UTC flag survives too.
  Map<String, Object?> toJson() => {
    'habitId': habitId,
    'dayKey': dayKey,
    'target': target.inMicroseconds,
    'startedAt': startedAt.toIso8601String(),
    'accumulated': accumulated.inMicroseconds,
    'running': running,
  };
}
