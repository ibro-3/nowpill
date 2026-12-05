import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../habits/habit_providers.dart';
import 'selected_day.dart';
import 'today_view_model.dart';

/// The Today dashboard's derived view model: habits due on the selected day
/// and their check-in state — all reactive.
final todayViewModelProvider = Provider<TodayViewModel>((ref) {
  final habits = ref.watch(activeHabitsProvider).value ?? const <Habit>[];
  final checkins =
      ref.watch(allCheckinsProvider).value ?? const <HabitCheckin>[];
  final pausedIds = ref.watch(pausedTodayHabitIdsProvider);
  final day = ref.watch(selectedDayValueProvider);

  return computeTodayViewModel(
    habits: habits,
    checkins: checkins,
    now: day,
    pausedHabitIds: pausedIds,
  );
});
