/// Session-only focus timer for the Routine Runner. Pure Dart, no storage:
/// logging a habit remains the normal check-in; the timer is a tool while
/// doing it. Three modes share one elapsed clock:
///
/// * `countdown` — counts down from [countdownTarget]; clamps at zero.
/// * `stopwatch` — counts up, unbounded.
/// * `pomodoro` — alternates [focusLength] focus and [restLength] rest
///   phases; [completedPomodoros] counts finished focus phases.
class HabitTimerSession {
  HabitTimerSession() {
    _countdownTarget = const Duration(minutes: 10);
  }

  /// Length of one Pomodoro focus phase.
  static const Duration focusLength = Duration(minutes: 25);

  /// Length of the rest phase between focuses.
  static const Duration restLength = Duration(minutes: 5);

  /// One focus + rest cycle.
  static const Duration pomodoroCycle = Duration(minutes: 30);

  TimerMode _mode = TimerMode.countdown;
  Duration _elapsed = Duration.zero;
  Duration _countdownTarget = const Duration(minutes: 10);
  bool _running = false;

  TimerMode get mode => _mode;
  Duration get elapsed => _elapsed;
  bool get running => _running;
  Duration get countdownTarget => _countdownTarget;

  /// Time left in countdown mode (clamped at zero); null otherwise.
  Duration? get remaining {
    if (_mode != TimerMode.countdown) return null;
    final left = _countdownTarget - _elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  /// Whether a countdown has reached its target.
  bool get isFinished =>
      _mode == TimerMode.countdown && _elapsed >= _countdownTarget;

  /// Current Pomodoro phase (meaningful only in pomodoro mode).
  PomodoroPhase get phase {
    final position = _elapsed.inMicroseconds % pomodoroCycle.inMicroseconds;
    return position < focusLength.inMicroseconds
        ? PomodoroPhase.focus
        : PomodoroPhase.rest;
  }

  /// Focus phases finished so far. A focus that just ended counts while the
  /// rest phase is showing.
  int get completedPomodoros {
    final cycles = _elapsed.inMicroseconds ~/ pomodoroCycle.inMicroseconds;
    final inCycle = _elapsed.inMicroseconds % pomodoroCycle.inMicroseconds;
    return cycles + (inCycle >= focusLength.inMicroseconds ? 1 : 0);
  }

  /// 0…1 progress of the current unit (countdown target, Pomodoro phase,
  /// or the stopwatch's hour).
  double get progress {
    switch (_mode) {
      case TimerMode.countdown:
        if (_countdownTarget <= Duration.zero) return 1;
        return (_elapsed.inMicroseconds / _countdownTarget.inMicroseconds)
            .clamp(0.0, 1.0);
      case TimerMode.stopwatch:
        return ((_elapsed.inMinutes % 60) / 60).clamp(0.0, 1.0);
      case TimerMode.pomodoro:
        final position = _elapsed.inMicroseconds % pomodoroCycle.inMicroseconds;
        if (phase == PomodoroPhase.focus) {
          return (position / focusLength.inMicroseconds).clamp(0.0, 1.0);
        }
        final inRest = position - focusLength.inMicroseconds;
        return (inRest / restLength.inMicroseconds).clamp(0.0, 1.0);
    }
  }

  void start() => _running = true;

  void pause() => _running = false;

  void reset() {
    _elapsed = Duration.zero;
    _running = false;
  }

  void setMode(TimerMode mode) {
    if (mode == _mode) return;
    _mode = mode;
    _elapsed = Duration.zero;
    _running = false;
  }

  void setCountdownTarget(Duration target) {
    _countdownTarget = target < const Duration(minutes: 1)
        ? const Duration(minutes: 1)
        : target;
    if (_elapsed > _countdownTarget) _elapsed = _countdownTarget;
  }

  /// Advances the clock by [delta] when running. Countdown clamps at its
  /// target (and stops itself); the other modes accumulate freely.
  void tick(Duration delta) {
    if (!_running || delta <= Duration.zero) return;
    _elapsed += delta;
    if (_mode == TimerMode.countdown && _elapsed >= _countdownTarget) {
      _elapsed = _countdownTarget;
      _running = false;
    }
  }
}

enum TimerMode { countdown, stopwatch, pomodoro }

enum PomodoroPhase { focus, rest }
