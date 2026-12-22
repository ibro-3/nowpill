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

/// Everything [compareUpNext] needs to know about one habit.
///
/// Plain values so the precedence stays pure: the Today provider gathers the
/// facts (only for open habits, so done ones cost nothing), the comparator
/// ranks them.
class UpNextFacts {
  const UpNextFacts({
    required this.habitId,
    required this.name,
    required this.sortOrder,
    required this.checkedToday,
    required this.reminderMinutes,
    required this.stackedAfterUuid,
    required this.anchorCheckedToday,
    required this.currentStreak,
    required this.usualHour,
  });

  final int habitId;
  final String name;
  final int sortOrder;
  final bool checkedToday;

  /// The habit's reminder as minutes since local midnight, or null.
  final int? reminderMinutes;

  /// The habit this one is stacked after, or null.
  final String? stackedAfterUuid;

  /// Whether the anchor named by [stackedAfterUuid] is already done today.
  final bool anchorCheckedToday;

  final int currentStreak;

  /// Median usual completion hour (local), or null when unknown.
  final int? usualHour;
}

/// Minutes after a habit's expected time before its streak counts as at risk.
const int upNextGraceMinutes = 120;

/// How long a reminder from just before midnight keeps counting as due.
///
/// At 00:30 a 23:30 reminder is the most recent one, but by the morning it
/// belongs to yesterday. Six hours keeps the early-morning case due without
/// treating a reminder later today as overdue.
const int reminderMidnightCarryMinutes = 6 * 60;

/// Whether [reminderMinutes] has come by [nowMinutes], midnight included.
///
/// The plain comparison covers the same day; the carry covers a reminder that
/// passed just before midnight (23:30 is still due at 00:30).
bool _reminderDue(int? reminderMinutes, int nowMinutes) {
  if (reminderMinutes == null) return false;
  if (reminderMinutes <= nowMinutes) return true;
  return nowMinutes + 24 * 60 - reminderMinutes <= reminderMidnightCarryMinutes;
}

/// Ranks two habits for the Today Up Next card.
///
/// Lexicographic, most urgent key first:
/// 1. unchecked before checked;
/// 2. a reminder due now (`reminderMinutes <= nowMinutes`);
/// 3. stacked after a habit checked today (the next step of a chain);
/// 4. an at-risk streak (streak > 0 and at least [upNextGraceMinutes] past
///    `max(usualHour, reminderMinutes)`), strongest streak first;
/// 5. the user's [sort] through [compareHabitOrder].
///
/// [nowMinutes] is the local wall clock as minutes since midnight. Pure Dart
/// on plain values, like [compareHabitOrder].
int compareUpNext(
  UpNextFacts a,
  UpNextFacts b, {
  required int nowMinutes,
  HabitSort sort = HabitSort.manual,
}) {
  // Open habits always lead done ones.
  if (a.checkedToday != b.checkedToday) return a.checkedToday ? 1 : -1;

  // A reminder whose time has come is the most concrete thing to do next.
  final aReminderDue = _reminderDue(a.reminderMinutes, nowMinutes);
  final bReminderDue = _reminderDue(b.reminderMinutes, nowMinutes);
  if (aReminderDue != bReminderDue) return aReminderDue ? -1 : 1;

  // The next step of a stack the user is already working through.
  final aStacked = a.stackedAfterUuid != null && a.anchorCheckedToday;
  final bStacked = b.stackedAfterUuid != null && b.anchorCheckedToday;
  if (aStacked != bStacked) return aStacked ? -1 : 1;

  // A streak that is late and can still be saved: the bigger it is, the more
  // the user has to lose, so it leads.
  final aAtRisk = _streakAtRisk(a, nowMinutes);
  final bAtRisk = _streakAtRisk(b, nowMinutes);
  if (aAtRisk != bAtRisk) return aAtRisk ? -1 : 1;
  if (aAtRisk && a.currentStreak != b.currentStreak) {
    return b.currentStreak.compareTo(a.currentStreak);
  }

  return compareHabitOrder(
    sort: sort,
    aSortOrder: a.sortOrder,
    bSortOrder: b.sortOrder,
    aName: a.name,
    bName: b.name,
    aReminderMinutes: a.reminderMinutes,
    bReminderMinutes: b.reminderMinutes,
    aStreak: a.currentStreak,
    bStreak: b.currentStreak,
  );
}

/// Whether [facts]' streak is late enough to be at risk right now.
bool _streakAtRisk(UpNextFacts facts, int nowMinutes) {
  if (facts.currentStreak <= 0) return false;
  int? expected;
  final usual = facts.usualHour;
  if (usual != null) expected = usual * 60;
  final reminder = facts.reminderMinutes;
  if (reminder != null && (expected == null || reminder > expected)) {
    expected = reminder;
  }
  if (expected == null) return false;
  return nowMinutes >= expected + upNextGraceMinutes;
}
