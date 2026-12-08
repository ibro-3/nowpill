import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/habit_timer.dart';

void main() {
  group('countdown', () {
    test('ticks down, clamps at zero, and reports finished', () {
      final s = HabitTimerSession()
        ..setCountdownTarget(const Duration(minutes: 10))
        ..start();

      s.tick(const Duration(minutes: 4));
      expect(s.remaining, const Duration(minutes: 6));
      expect(s.isFinished, isFalse);

      s.tick(const Duration(minutes: 30));
      expect(s.remaining, Duration.zero);
      expect(s.isFinished, isTrue);
      expect(s.elapsed, const Duration(minutes: 10));
    });

    test('pause stops the clock and resume continues without drift', () {
      final s = HabitTimerSession()
        ..setCountdownTarget(const Duration(minutes: 5))
        ..start()
        ..tick(const Duration(minutes: 1))
        ..pause()
        ..tick(const Duration(minutes: 1));

      expect(s.remaining, const Duration(minutes: 4));
      expect(s.running, isFalse);

      s
        ..start()
        ..tick(const Duration(minutes: 1));
      expect(s.remaining, const Duration(minutes: 3));
    });

    test('reset clears elapsed and stops', () {
      final s = HabitTimerSession()
        ..setCountdownTarget(const Duration(minutes: 5))
        ..start()
        ..tick(const Duration(minutes: 2))
        ..reset();

      expect(s.elapsed, Duration.zero);
      expect(s.running, isFalse);
    });

    test('switching mode resets the session', () {
      final s = HabitTimerSession()
        ..start()
        ..tick(const Duration(minutes: 2))
        ..setMode(TimerMode.stopwatch);

      expect(s.elapsed, Duration.zero);
      expect(s.mode, TimerMode.stopwatch);
    });
  });

  group('pomodoro', () {
    test('cycles focus then rest and counts completed focuses once', () {
      final s = HabitTimerSession()
        ..setMode(TimerMode.pomodoro)
        ..start();

      expect(s.phase, PomodoroPhase.focus);
      expect(s.completedPomodoros, 0);

      s.tick(HabitTimerSession.focusLength - const Duration(minutes: 1));
      expect(s.phase, PomodoroPhase.focus);
      expect(s.completedPomodoros, 0);

      s.tick(const Duration(minutes: 2));
      expect(s.phase, PomodoroPhase.rest);
      expect(s.completedPomodoros, 1);

      s.tick(HabitTimerSession.restLength);
      expect(s.phase, PomodoroPhase.focus);
      expect(s.completedPomodoros, 1);

      s.tick(HabitTimerSession.focusLength);
      expect(s.phase, PomodoroPhase.rest);
      expect(s.completedPomodoros, 2);
    });

    test('progress runs per phase from 0 to 1', () {
      final s = HabitTimerSession()
        ..setMode(TimerMode.pomodoro)
        ..start()
        ..tick(HabitTimerSession.focusLength ~/ 2);

      expect(s.progress, closeTo(0.5, 0.02));
    });
  });

  test('stopwatch counts up without a target', () {
    final s = HabitTimerSession()
      ..setMode(TimerMode.stopwatch)
      ..start()
      ..tick(const Duration(minutes: 90));

    expect(s.elapsed, const Duration(minutes: 90));
    expect(s.remaining, isNull);
    expect(s.isFinished, isFalse);
  });
}
