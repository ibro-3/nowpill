import 'package:flutter/widgets.dart';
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

/// Whether Today may open the evening wrap-up on its own.
///
/// The ritual is wall-clock driven, which would make every widget test
/// change behavior depending on the hour the suite runs at. Under the
/// flutter_test binding this is off by default; the wrap-up's own tests
/// override it to true and inject a clock. Real app runs always get `true`.
final wrapUpAutoShowProvider = Provider<bool>((ref) {
  return !WidgetsBinding.instance.runtimeType.toString().endsWith(
    'TestWidgetsFlutterBinding',
  );
});

/// Clock used by wrap-up triggers outside the Today screen (app resume and
/// re-tapping Today). Today still passes its own injectable clock, which
/// takes precedence; this exists because the shell has no clock of its own.
final wrapUpClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);
