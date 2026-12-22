import 'package:flutter_test/flutter_test.dart';
import 'package:nowpill/data/db/app_database.dart';
import 'package:nowpill/domain/enums.dart';
import 'package:nowpill/domain/habit_ordering.dart';
import 'package:nowpill/features/today/today_view_model.dart';

Habit habit(int id, {String? name, int sortOrder = 0, DateTime? reminder}) =>
    Habit(
      id: id,
      uuid: 'uuid-$id',
      updatedAt: DateTime(2026, 1, 1),
      name: name ?? 'Habit $id',
      iconKey: 'spark',
      color: 0xFF2DD4A8,
      scheduleType: HabitScheduleType.daily,
      reminderTime: reminder,
      freezeMode: FreezeMode.auto,
      kind: HabitKind.build,
      goalMode: GoalMode.atLeast,
      timed: false,
      createdAt: DateTime(2026, 1, 1),
      sortOrder: sortOrder,
    );

HabitCheckin checkin(int habitId, String date) => HabitCheckin(
  id: habitId,
  uuid: 'checkin-$habitId',
  updatedAt: DateTime(2026, 1, 1),
  habitId: habitId,
  habitUuid: 'uuid-$habitId',
  date: date,
);

/// The Today view model is shared with the widget snapshot, so the sort it
/// applies must be opt-in and must never disturb the unchecked-first rule.
void main() {
  final now = DateTime(2026, 1, 5, 9);

  test('defaults to the manual order', () {
    final vm = computeTodayViewModel(
      habits: [habit(2, sortOrder: 1), habit(1, sortOrder: 0)],
      checkins: const [],
      now: now,
    );
    expect(vm.habits.map((h) => h.habit.id), [1, 2]);
  });

  test('name sort applies inside the unchecked-first grouping', () {
    final vm = computeTodayViewModel(
      habits: [
        habit(1, name: 'Zeta'),
        habit(2, name: 'alpha'),
      ],
      checkins: const [],
      now: now,
      habitSort: HabitSort.name,
    );
    expect(vm.habits.map((h) => h.habit.name), ['alpha', 'Zeta']);
  });

  test('checked habits stay below unchecked under a name sort', () {
    final vm = computeTodayViewModel(
      habits: [
        habit(1, name: 'Alpha'),
        habit(2, name: 'Beta'),
      ],
      checkins: [checkin(1, '2026-01-05')],
      now: now,
      habitSort: HabitSort.name,
    );
    expect(vm.habits.map((h) => h.habit.id), [2, 1]);
  });

  test('streak sort uses the supplied streak map', () {
    final vm = computeTodayViewModel(
      habits: [habit(1), habit(2)],
      checkins: const [],
      now: now,
      habitSort: HabitSort.streak,
      streakById: {1: 2, 2: 9},
    );
    expect(vm.habits.map((h) => h.habit.id), [2, 1]);
  });

  test('next due sorts by reminder and keeps unreminded habits last', () {
    final vm = computeTodayViewModel(
      habits: [
        habit(1, reminder: DateTime(2026, 1, 1, 20)),
        habit(2),
        habit(3, reminder: DateTime(2026, 1, 1, 8)),
      ],
      checkins: const [],
      now: now,
      habitSort: HabitSort.nextDue,
    );
    expect(vm.habits.map((h) => h.habit.id), [3, 1, 2]);
  });
}
