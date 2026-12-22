import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/domain/habit_timer_state.dart';

/// Persisted timer state (v0.70): pure elapsed/remaining math, pause/resume
/// bookkeeping and the JSON shape the store round-trips.
void main() {
  final start = DateTime(2026, 12, 22, 9);

  HabitTimerState running({Duration target = const Duration(minutes: 10)}) =>
      HabitTimerState(
        habitId: 1,
        dayKey: '2026-12-22',
        target: target,
        startedAt: start,
        running: true,
      );

  group('elapsed and remaining', () {
    test('a 10-minute target started at 09:00 is finished at 09:10', () {
      final state = running();

      expect(
        state.elapsedAt(DateTime(2026, 12, 22, 9, 4)),
        const Duration(minutes: 4),
      );
      expect(
        state.remainingAt(DateTime(2026, 12, 22, 9, 4)),
        const Duration(minutes: 6),
      );
      expect(state.finishedAt(DateTime(2026, 12, 22, 9, 9)), isFalse);
      expect(state.finishedAt(DateTime(2026, 12, 22, 9, 10)), isTrue);
    });

    test('remaining never goes negative', () {
      final state = running();

      expect(state.remainingAt(DateTime(2026, 12, 22, 10)), Duration.zero);
      expect(state.remainingAt(DateTime(2026, 12, 23)), Duration.zero);
    });

    test('a clock that jumps backwards never yields negative elapsed', () {
      final state = running();

      expect(state.elapsedAt(DateTime(2026, 12, 22, 8, 55)), Duration.zero);
    });

    test('a paused state keeps its frozen elapsed', () {
      final paused = running().pauseAt(DateTime(2026, 12, 22, 9, 4));

      expect(paused.running, isFalse);
      expect(
        paused.elapsedAt(DateTime(2026, 12, 22, 11)),
        const Duration(minutes: 4),
      );
    });
  });

  group('pause and resume', () {
    test('paused at 09:04 and resumed at 09:30 finishes at 09:36', () {
      final paused = running().pauseAt(DateTime(2026, 12, 22, 9, 4));
      expect(paused.accumulated, const Duration(minutes: 4));

      final resumed = paused.resumeAt(DateTime(2026, 12, 22, 9, 30));
      expect(resumed.running, isTrue);
      expect(resumed.startedAt, DateTime(2026, 12, 22, 9, 30));
      expect(resumed.accumulated, const Duration(minutes: 4));
      expect(resumed.finishedAt(DateTime(2026, 12, 22, 9, 35)), isFalse);
      expect(resumed.finishedAt(DateTime(2026, 12, 22, 9, 36)), isTrue);
    });

    test('pausing a paused state or resuming a running one is a no-op', () {
      final paused = running().pauseAt(DateTime(2026, 12, 22, 9, 4));

      expect(
        paused.pauseAt(DateTime(2026, 12, 22, 9, 30)).accumulated,
        const Duration(minutes: 4),
      );
      expect(
        running().resumeAt(DateTime(2026, 12, 22, 9, 30)).startedAt,
        start,
      );
    });
  });

  group('logged minutes', () {
    test('is at least one minute', () {
      expect(running().loggedMinutesAt(start), 1);
      expect(
        running().loggedMinutesAt(start.add(const Duration(seconds: 20))),
        1,
      );
    });

    test('rounds to the nearest minute', () {
      final state = running();

      expect(
        state.loggedMinutesAt(
          start.add(const Duration(minutes: 4, seconds: 29)),
        ),
        4,
      );
      expect(
        state.loggedMinutesAt(
          start.add(const Duration(minutes: 4, seconds: 31)),
        ),
        5,
      );
    });

    test('includes accumulated time from earlier runs', () {
      final paused = running().pauseAt(DateTime(2026, 12, 22, 9, 4));

      expect(paused.loggedMinutesAt(DateTime(2026, 12, 22, 9, 34)), 4);
    });
  });

  group('json', () {
    test('round-trips exactly', () {
      final state = running(target: const Duration(minutes: 5))
          .pauseAt(DateTime(2026, 12, 22, 9, 4, 17, 250, 500));
      final restored = HabitTimerState.fromJson(
        jsonDecode(jsonEncode(state.toJson())) as Map<String, Object?>,
      );

      expect(restored.toJson(), state.toJson());
      expect(restored.habitId, state.habitId);
      expect(restored.dayKey, state.dayKey);
      expect(restored.target, state.target);
      expect(restored.startedAt, state.startedAt);
      expect(restored.accumulated, state.accumulated);
      expect(restored.running, state.running);
    });

    test('round-trips a running state with zero accumulated', () {
      final restored = HabitTimerState.fromJson(
        jsonDecode(jsonEncode(running().toJson())) as Map<String, Object?>,
      );

      expect(restored.running, isTrue);
      expect(restored.accumulated, Duration.zero);
      expect(restored.startedAt, start);
    });
  });
}
