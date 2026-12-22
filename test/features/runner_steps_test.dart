import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/features/runner/runner_steps.dart';
import 'package:nowpill/features/today/today_view_model.dart';

Habit habit(int id, {int? routineId, String? stackedAfterUuid}) => Habit(
  id: id,
  uuid: 'uuid-$id',
  stackedAfterUuid: stackedAfterUuid,
  updatedAt: DateTime(2026, 1, 1),
  name: 'Habit $id',
  iconKey: 'spark',
  color: 0xFF000000,
  scheduleType: HabitScheduleType.daily,
  freezeMode: FreezeMode.auto,
  kind: HabitKind.build,
  routineId: routineId,
  goalMode: GoalMode.atLeast,
  timed: false,
  createdAt: DateTime(2026, 1, 1),
  sortOrder: id,
);

TodayHabit item(
  int id, {
  int? routineId,
  bool done = false,
  String? stackedAfterUuid,
}) => TodayHabit(
  habit: habit(id, routineId: routineId, stackedAfterUuid: stackedAfterUuid),
  checkedToday: done,
);

void main() {
  group('computeRunnerSteps', () {
    test('keeps only unchecked habits of the routine, in order', () {
      final steps = computeRunnerSteps(
        habits: [
          item(1, routineId: 7),
          item(2, routineId: 9),
          item(3, routineId: 7, done: true),
          item(4, routineId: 7),
          item(5),
        ],
        routineId: 7,
      );

      expect(steps.map((s) => s.habit.id), [1, 4]);
    });

    test('routineId -1 selects unrouted habits', () {
      final steps = computeRunnerSteps(
        habits: [item(1, routineId: 7), item(2), item(3)],
        routineId: -1,
      );

      expect(steps.map((s) => s.habit.id), [2, 3]);
    });

    test('stacking orders predecessors before dependents', () {
      final steps = computeRunnerSteps(
        habits: [
          item(3, routineId: 7, stackedAfterUuid: 'uuid-2'),
          item(2, routineId: 7, stackedAfterUuid: 'uuid-1'),
          item(1, routineId: 7),
        ],
        routineId: 7,
      );

      expect(steps.map((s) => s.habit.id), [1, 2, 3]);
    });

    test('stacking cycles fall back without hanging', () {
      final steps = computeRunnerSteps(
        habits: [
          item(1, routineId: 7, stackedAfterUuid: 'uuid-2'),
          item(2, routineId: 7, stackedAfterUuid: 'uuid-1'),
        ],
        routineId: 7,
      );

      expect(steps.map((s) => s.habit.id), containsAll([1, 2]));
      expect(steps, hasLength(2));
    });

    test('empty when everything in the routine is done', () {
      final steps = computeRunnerSteps(
        habits: [item(1, routineId: 7, done: true)],
        routineId: 7,
      );

      expect(steps, isEmpty);
    });
  });
}
