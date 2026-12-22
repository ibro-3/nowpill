import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/logged_async_value.dart';
import '../../core/settings/app_settings_provider.dart';
import '../../data/db/app_database.dart';
import '../../domain/habit_ordering.dart';
import '../habits/habit_providers.dart';
import 'selected_day.dart';
import 'today_view_model.dart';

/// The Today dashboard's derived view model: habits due on the selected day
/// and their check-in state — all reactive.
final todayViewModelProvider = Provider<TodayViewModel>((ref) {
  final habits = ref.watch(activeHabitsProvider).loggedValue ?? const <Habit>[];
  final checkins =
      ref.watch(allCheckinsProvider).loggedValue ?? const <HabitCheckin>[];
  final pausedIds = ref.watch(pausedTodayHabitIdsProvider);
  final day = ref.watch(selectedDayValueProvider);
  final sort = ref.watch(currentSettingsProvider).habitSort;
  // Only pay for per-habit streak replay when the chosen sort needs it.
  final streaks = sort == HabitSort.streak
      ? {
          for (final habit in habits)
            habit.id: ref.watch(habitStreakProvider(habit.id)).currentStreak,
        }
      : const <int, int>{};

  return computeTodayViewModel(
    habits: habits,
    checkins: checkins,
    now: day,
    pausedHabitIds: pausedIds,
    habitSort: sort,
    streakById: streaks,
  );
});

/// The habit the Today Up Next card should feature, or null when nothing is
/// open.
///
/// Applies [compareUpNext] over the dashboard's habits: a due reminder, then
/// the next step of a checked stack, then the streak most at risk, and
/// finally the user's sort. Streak and usual-hour facts are only gathered for
/// unchecked candidates, so done habits cost no history replay.
///
/// Reads the live clock, not the midnight-cached day provider: the latter only
/// recomputes once a day, which would freeze this ranking at the app-start
/// time.
final upNextItemProvider = Provider<TodayHabit?>((ref) {
  final vm = ref.watch(todayViewModelProvider);
  final open = [
    for (final item in vm.habits)
      if (!item.checkedToday) item,
  ];
  if (open.isEmpty) return null;

  final now = ref.watch(upNextClockProvider)();
  final nowMinutes = now.hour * 60 + now.minute;
  final sort = ref.watch(currentSettingsProvider).habitSort;
  final byUuid = {for (final item in vm.habits) item.habit.uuid: item};

  UpNextFacts factsFor(TodayHabit item) {
    final habit = item.habit;
    final anchorUuid = habit.stackedAfterUuid;
    final anchor = anchorUuid == null ? null : byUuid[anchorUuid];
    return UpNextFacts(
      habitId: habit.id,
      name: habit.name,
      sortOrder: habit.sortOrder,
      checkedToday: item.checkedToday,
      reminderMinutes: item.reminderMinutes,
      stackedAfterUuid: anchorUuid,
      anchorCheckedToday: anchor?.checkedToday ?? false,
      currentStreak: ref.watch(habitStreakProvider(habit.id)).currentStreak,
      usualHour: ref.watch(habitUsualHourProvider(habit.id)),
    );
  }

  var winner = open.first;
  var winnerFacts = factsFor(winner);
  for (final item in open.skip(1)) {
    final facts = factsFor(item);
    if (compareUpNext(facts, winnerFacts, nowMinutes: nowMinutes, sort: sort) <
        0) {
      winner = item;
      winnerFacts = facts;
    }
  }
  return winner;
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

/// Clock for Up Next's "due now" ranking. Defaults to the real wall clock;
/// tests override it with a fixed time.
final upNextClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Clock used by wrap-up triggers outside the Today screen (app resume and
/// re-tapping Today). Today still passes its own injectable clock, which
/// takes precedence; this exists because the shell has no clock of its own.
final wrapUpClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);
