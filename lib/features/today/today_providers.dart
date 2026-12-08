import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../../domain/date_utils.dart';
import '../habits/habit_providers.dart';
import 'selected_day.dart';
import 'today_view_model.dart';

/// Ticking wall clock for Today time-of-day decisions (which time block is
/// current). Emits immediately, then once a minute (time blocks are
/// minute-granular), so the current-block badge and greeting keep moving
/// while the app stays open across a block boundary. Overridable in tests
/// with a fake clock stream. Distinct from the selected day, which is
/// date-only.
final todayNowProvider = StreamProvider<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream<DateTime>.periodic(
    const Duration(minutes: 1),
    (_) => DateTime.now(),
  );
});

/// The Today dashboard's derived view model: habits due on the selected day
/// and their check-in state — all reactive.
final todayViewModelProvider = Provider<TodayViewModel>((ref) {
  final habits = ref.watch(activeHabitsProvider).value ?? const <Habit>[];
  final checkins =
      ref.watch(allCheckinsProvider).value ?? const <HabitCheckin>[];
  final pausedIds = ref.watch(pausedTodayHabitIdsProvider);
  final day = ref.watch(selectedDayValueProvider);

  // Explicit skips for the selected day hide habits from the due list for
  // display only. (Kept separate from the vacation-paused set so skipped
  // habits are never labelled "Paused for vacation"; streak impact flows
  // through the domain skippedDates instead.)
  final dayKey = formatDate(day);
  final skippedIds = {
    for (final skip in ref.watch(allSkipsProvider).value ?? const <HabitSkip>[])
      if (skip.date == dayKey) skip.habitId,
  };

  return computeTodayViewModel(
    habits: habits,
    checkins: checkins,
    now: day,
    pausedHabitIds: pausedIds,
    skippedHabitIds: skippedIds,
  );
});
