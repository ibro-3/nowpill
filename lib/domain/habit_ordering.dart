import 'search.dart';

/// How habit lists are ordered. Persisted in the app settings so Habits and
/// Today share one choice.
enum HabitSort {
  /// The user's own order (drag-to-reorder on Habits).
  manual,

  /// Habits with a reminder first, by time of day; no reminder goes last.
  nextDue,

  /// Strongest current streak first.
  streak,

  /// Accent- and case-insensitive alphabetical order.
  name,
}

/// Orders two habits for display.
///
/// Pure Dart on plain values so the Habits feed and the Today dashboard use
/// the exact same rule without either owning it. Ties fall back to the manual
/// order and then the name, so equal keys never make rows jump around.
int compareHabitOrder({
  required HabitSort sort,
  required int aSortOrder,
  required int bSortOrder,
  required String aName,
  required String bName,
  required int? aReminderMinutes,
  required int? bReminderMinutes,
  required int aStreak,
  required int bStreak,
}) {
  final result = switch (sort) {
    HabitSort.manual => aSortOrder.compareTo(bSortOrder),
    HabitSort.nextDue => (aReminderMinutes ?? 24 * 60).compareTo(
      bReminderMinutes ?? 24 * 60,
    ),
    HabitSort.streak => bStreak.compareTo(aStreak),
    HabitSort.name => normalizeForSearch(
      aName,
    ).compareTo(normalizeForSearch(bName)),
  };
  if (result != 0) return result;
  return aSortOrder.compareTo(bSortOrder);
}
