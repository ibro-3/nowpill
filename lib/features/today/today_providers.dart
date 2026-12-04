import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../habits/habit_providers.dart';
import '../tasks/task_providers.dart';
import 'selected_day.dart';
import 'today_view_model.dart';

/// The Today dashboard's derived view model: overdue tasks, habits due today,
/// tasks due today, and items completed today — all reactive.
final todayViewModelProvider = Provider<TodayViewModel>((ref) {
  final tasks = ref.watch(allTasksProvider).value ?? const <Task>[];
  final habits = ref.watch(activeHabitsProvider).value ?? const <Habit>[];
  final checkins =
      ref.watch(allCheckinsProvider).value ?? const <HabitCheckin>[];
  final pausedIds = ref.watch(pausedTodayHabitIdsProvider);
  final day = ref.watch(selectedDayValueProvider);

  return computeTodayViewModel(
    tasks: tasks,
    habits: habits,
    checkins: checkins,
    now: day,
    pausedHabitIds: pausedIds,
  );
});
