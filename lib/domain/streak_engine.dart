import 'date_utils.dart';
import 'enums.dart';
import 'habit_schedule.dart';
import 'vacation.dart';

/// The derived streak state for a habit, replayed purely from its check-in
/// history and schedule. No mutable counters are stored — this is recomputed
/// from source data, so backfilling a past day automatically refunds any
/// freeze it would have consumed.
class StreakResult {
  const StreakResult({
    required this.currentStreak,
    required this.bestStreak,
    required this.tokens,
    required this.frozenDates,
    required this.earnEvents,
    required this.completedDays,
  });

  /// The active streak length as of `today`.
  ///
  /// Day-based habits: consecutive satisfied scheduled days ending today (or
  /// the most recent scheduled day). Weekly-target habits: consecutive
  /// completed weeks ending with the current week. Monthly-target habits:
  /// consecutive completed calendar months ending with the current month.
  final int currentStreak;

  /// The longest streak ever reached.
  final int bestStreak;

  /// Freeze tokens currently in the wallet (0…[maxTokens]).
  final int tokens;

  /// Days where a freeze was auto-consumed to bridge a missed scheduled day
  /// (`yyyy-MM-dd`). Rendered as ❄ on the heatmap.
  final Set<String> frozenDates;

  /// Days where a token was earned (`yyyy-MM-dd`).
  final Set<String> earnEvents;

  /// Total check-ins counted (for stats). For quit habits this is the number
  /// of clean days since the quit date.
  final int completedDays;

  static const StreakResult empty = StreakResult(
    currentStreak: 0,
    bestStreak: 0,
    tokens: 0,
    frozenDates: {},
    earnEvents: {},
    completedDays: 0,
  );
}

/// Maximum freeze tokens a habit can hold.
const int maxTokens = 3;

/// Scheduled days needed to earn one freeze token (day-based habits).
const int daysPerToken = 7;

/// Completed weeks needed to earn one freeze token (weekly-target habits).
const int weeksPerToken = 4;

/// Completed calendar months needed to earn one freeze token (monthly-target
/// habits). Local decision: weekly stays at one token per 4 weeks.
const int monthsPerToken = 2;

/// Replays a habit's check-in history to derive its streak state.
///
/// [schedule] determines which days are scheduled. [checkins] is the set of
/// `yyyy-MM-dd` days the habit was completed (order-independent). [today] is
/// the current calendar day; [startDate] is the first day the habit existed
/// (its creation day) — days before it are not counted as misses.
///
/// Rules (locked):
/// * Strict: a missed scheduled day resets the streak unless a freeze token is
///   auto-consumed to bridge it.
/// * Today counts immediately if checked; today is never "missed".
/// * Earn 1 token per [daysPerToken] streak days (day-based), per
///   [weeksPerToken] completed weeks (weekly-target), or per
///   [monthsPerToken] completed months (monthly-target); wallet caps at
///   [maxTokens].
/// * A freeze bridges exactly one missed scheduled day and keeps the streak
///   alive (the frozen day counts toward the streak length).
///
/// For weekly-target habits, streaks count completed weeks (a week is complete
/// when it has ≥ `targetPerWeek` check-ins). The current week counts as soon as
/// its target is met. Missed weeks consume a freeze if available.
///
/// [freezeMode] selects how freezes are spent:
/// * [FreezeMode.auto] (default) — a missed scheduled day auto-consumes a token
///   if one is available; freezes are derived purely from history.
/// * [FreezeMode.manual] — a missed day is bridged only when [manualFreezes]
///   contains an explicit freeze for it (the day for day-based habits, the
///   week's Monday for weekly-target) AND a token is available at that point in
///   the replay. Tokens are still earned by the same cadence.
///
/// In both modes a real check-in always wins over a freeze, so backfilling a
/// frozen day refunds the token (the freeze is simply not needed/consumed).
///
/// [targetAmount] enables measurable habits (v0.3.0): when non-null, a day
/// only counts toward the streak if its logged [amounts] entry reaches the
/// target (100%). Partial progress is UI-only — it never extends the streak.
/// A check-in without an amount counts as full (legacy / one-tap check-ins).
/// When [targetAmount] is null the output is byte-identical to pre-v0.3.0.
/// For weekly-target habits each fully-met day counts once toward the weekly
/// target; partial days do not count.
///
/// v0.6 adds two opt-in dimensions, both no-ops with their defaults:
/// * [pausedDates] (`yyyy-MM-dd`) marks planned vacation days. They are
///   neutral: no check-in needed, no miss, no token spent, no streak gained.
///   A real check-in on a paused day still counts.
/// * [skippedDates] (`yyyy-MM-dd`, schema v10) marks days the user explicitly
///   skipped. For streak purposes a skip is *exactly* a pause — neutral: no
///   miss, no token spent or earned, no streak gained; a real check-in that
///   day still counts. The two are merged before replay in every path
///   (day-based, weekly, monthly, quit) because the distinction is
///   presentational only (heatmap rendering), never streak semantics.
/// * [kind] = [HabitKind.quit] switches to the relapse model: every day from
///   [startDate] (the quit date) is clean by default, and only [relapses]
///   reset the streak. Freeze tokens are unused for quit habits.
StreakResult replayStreak({
  required HabitSchedule schedule,
  required Set<String> checkins,
  required DateTime today,
  required DateTime startDate,
  FreezeMode freezeMode = FreezeMode.auto,
  Set<String> manualFreezes = const {},
  double? targetAmount,
  Map<String, double> amounts = const {},
  HabitKind kind = HabitKind.build,
  Set<String> relapses = const {},
  Set<String> pausedDates = const {},
  Set<String> skippedDates = const {},
}) {
  // startDate is a calendar day ("the first day the habit existed"), not an
  // instant. Normalize to date-only local so a creation time later in the day
  // does not exclude same-day check-ins (parsed as local midnight).
  final startDay = DateTime(startDate.year, startDate.month, startDate.day);
  // Skips are neutral exactly like pauses for every replay path (see the
  // [skippedDates] doc above): merge once here so day-based, weekly,
  // monthly, and quit replay all share the identical semantics.
  final neutralDates = {...pausedDates, ...skippedDates};
  if (kind == HabitKind.quit) {
    return _replayQuit(
      today: DateTime(today.year, today.month, today.day),
      startDate: startDay,
      relapses: relapses,
      pausedDates: neutralDates,
    );
  }
  if (schedule.isDayBased) {
    return _replayDayBased(
      schedule: schedule,
      checkins: checkins,
      today: today,
      startDate: startDay,
      freezeMode: freezeMode,
      manualFreezes: manualFreezes,
      targetAmount: targetAmount,
      amounts: amounts,
      pausedDates: neutralDates,
    );
  }
  if (schedule.type == HabitScheduleType.monthlyTarget) {
    return _replayMonthlyTarget(
      schedule: schedule,
      checkins: checkins,
      today: today,
      startDate: startDay,
      freezeMode: freezeMode,
      manualFreezes: manualFreezes,
      targetAmount: targetAmount,
      amounts: amounts,
      pausedDates: neutralDates,
    );
  }
  return _replayWeeklyTarget(
    schedule: schedule,
    checkins: checkins,
    today: today,
    startDate: startDay,
    freezeMode: freezeMode,
    manualFreezes: manualFreezes,
    targetAmount: targetAmount,
    amounts: amounts,
    pausedDates: neutralDates,
  );
}

/// Whether a check-in on [key] satisfies the habit's numeric goal. With no
/// target every check-in counts; with a target a missing amount counts as
/// full (one-tap / legacy check-ins), otherwise the amount must reach it.
bool dayMeetsGoal(
  String key,
  double? targetAmount,
  Map<String, double> amounts,
) {
  if (targetAmount == null) return true;
  final amount = amounts[key];
  if (amount == null) return true;
  return amount >= targetAmount;
}

StreakResult _replayDayBased({
  required HabitSchedule schedule,
  required Set<String> checkins,
  required DateTime today,
  required DateTime startDate,
  required FreezeMode freezeMode,
  required Set<String> manualFreezes,
  required double? targetAmount,
  required Map<String, double> amounts,
  required Set<String> pausedDates,
}) {
  var current = 0;
  var best = 0;
  var tokens = 0;
  var completedDays = 0;
  final frozen = <String>{};
  final earns = <String>{};

  var day = DateTime(startDate.year, startDate.month, startDate.day);
  final end = DateTime(today.year, today.month, today.day);

  while (!day.isAfter(end)) {
    final key = formatDate(day);
    final isToday = daysBetween(day, end) == 0;
    final checked = checkins.contains(key);
    final metGoal = checked && dayMeetsGoal(key, targetAmount, amounts);
    // Every-N-days schedules anchor on the habit's start date.
    final due = schedule.isDueOn(day, anchor: startDate);
    final paused = pausedDates.contains(key);

    if (metGoal) {
      completedDays++;
      current++;
      if (current > best) best = current;
      if (current % daysPerToken == 0 && tokens < maxTokens) {
        tokens++;
        earns.add(key);
      }
    } else if (due && !isToday && !paused) {
      // A missed scheduled day that has fully elapsed (a partial measurable
      // day counts as missed — only 100% keeps the streak). In auto mode any
      // available token bridges it; in manual mode only an explicit freeze does.
      final bridged =
          freezeMode == FreezeMode.auto || manualFreezes.contains(key);
      if (bridged && tokens > 0) {
        tokens--;
        frozen.add(key);
        current++;
        if (current > best) best = current;
      } else {
        current = 0;
      }
    }
    // Unscheduled days, paused days, partial progress today, and
    // today-without-checkin leave the streak unchanged.

    day = nextDay(day);
  }

  return StreakResult(
    currentStreak: current,
    bestStreak: best,
    tokens: tokens,
    frozenDates: frozen,
    earnEvents: earns,
    completedDays: completedDays,
  );
}

StreakResult _replayWeeklyTarget({
  required HabitSchedule schedule,
  required Set<String> checkins,
  required DateTime today,
  required DateTime startDate,
  required FreezeMode freezeMode,
  required Set<String> manualFreezes,
  required double? targetAmount,
  required Map<String, double> amounts,
  required Set<String> pausedDates,
}) {
  final target = schedule.targetPerWeek ?? 1;
  var current = 0;
  var best = 0;
  var tokens = 0;
  var completedDays = 0;
  final frozen = <String>{};
  final earns = <String>{};

  // Count goal-met check-ins per week (Monday-start). For measurable habits a
  // partial day does not count toward the weekly target.
  final perWeek = <DateTime, int>{};
  for (final key in checkins) {
    final day = parseDate(key);
    if (day.isBefore(
      DateTime(startDate.year, startDate.month, startDate.day),
    )) {
      continue;
    }
    if (day.isAfter(today)) continue;
    if (!dayMeetsGoal(key, targetAmount, amounts)) continue;
    completedDays++;
    final week = startOfWeek(day);
    perWeek[week] = (perWeek[week] ?? 0) + 1;
  }

  var week = startOfWeek(startDate);
  final currentWeek = startOfWeek(today);

  while (!week.isAfter(currentWeek)) {
    final count = perWeek[week] ?? 0;
    final isCurrentWeek = daysBetween(week, currentWeek) == 0;
    final met = count >= target;

    if (met) {
      current++;
      if (current > best) best = current;
      if (current % weeksPerToken == 0 && tokens < maxTokens) {
        tokens++;
        earns.add(formatDate(week));
      }
    } else if (!isCurrentWeek &&
        !isWeekFullyPaused(
          weekStart: week,
          habitStart: startDate,
          today: today,
          pausedDates: pausedDates,
        )) {
      // A fully-elapsed week that missed its target. Only a *fully* paused
      // week is neutral — a few days off do not excuse the rest of the week.
      // Auto mode bridges with any available token; manual mode requires an
      // explicit freeze on the Monday.
      final weekKey = formatDate(week);
      final bridged =
          freezeMode == FreezeMode.auto || manualFreezes.contains(weekKey);
      if (bridged && tokens > 0) {
        tokens--;
        frozen.add(weekKey);
        current++;
        if (current > best) best = current;
      } else {
        current = 0;
      }
    }
    // The current week, if not yet met, is still in progress — no penalty.
    // Fully paused weeks are neutral in the same way.

    week = nextDay(week).add(const Duration(days: 6));
    week = startOfWeek(week);
  }

  return StreakResult(
    currentStreak: current,
    bestStreak: best,
    tokens: tokens,
    frozenDates: frozen,
    earnEvents: earns,
    completedDays: completedDays,
  );
}

/// Monthly-target replay (schema v10), mirroring [_replayWeeklyTarget] with
/// the calendar month as the period: a month is complete when it has ≥
/// `targetPerMonth` check-ins. The period boundary is the locale-independent
/// calendar month (streaks always use ISO weeks/months, never locale week
/// starts). The frozen/earn key is the first day of the month, and one token
/// is earned per [monthsPerToken] completed months. The current month counts
/// as soon as its target is met and is never penalized while in progress; a
/// fully elapsed month is neutral only when every active day is paused or
/// skipped (the merged neutral set arrives as [pausedDates]).
StreakResult _replayMonthlyTarget({
  required HabitSchedule schedule,
  required Set<String> checkins,
  required DateTime today,
  required DateTime startDate,
  required FreezeMode freezeMode,
  required Set<String> manualFreezes,
  required double? targetAmount,
  required Map<String, double> amounts,
  required Set<String> pausedDates,
}) {
  final target = schedule.targetPerMonth ?? 1;
  var current = 0;
  var best = 0;
  var tokens = 0;
  var completedDays = 0;
  final frozen = <String>{};
  final earns = <String>{};

  // Count goal-met check-ins per calendar month. For measurable habits a
  // partial day does not count toward the monthly target.
  final perMonth = <DateTime, int>{};
  final startDay = DateTime(startDate.year, startDate.month, startDate.day);
  for (final key in checkins) {
    final day = parseDate(key);
    if (day.isBefore(startDay)) continue;
    if (day.isAfter(today)) continue;
    if (!dayMeetsGoal(key, targetAmount, amounts)) continue;
    completedDays++;
    final month = DateTime(day.year, day.month, 1);
    perMonth[month] = (perMonth[month] ?? 0) + 1;
  }

  var month = DateTime(startDate.year, startDate.month, 1);
  final currentMonth = DateTime(today.year, today.month, 1);

  while (!month.isAfter(currentMonth)) {
    final count = perMonth[month] ?? 0;
    final isCurrentMonth = month == currentMonth;
    final met = count >= target;

    if (met) {
      current++;
      if (current > best) best = current;
      if (current % monthsPerToken == 0 && tokens < maxTokens) {
        tokens++;
        earns.add(formatDate(month));
      }
    } else if (!isCurrentMonth &&
        !isMonthFullyPaused(
          monthStart: month,
          habitStart: startDate,
          today: today,
          pausedDates: pausedDates,
        )) {
      // A fully-elapsed month that missed its target. Only a *fully*
      // neutral month is excused. Auto mode bridges with any available
      // token; manual mode requires an explicit freeze on the 1st.
      final monthKey = formatDate(month);
      final bridged =
          freezeMode == FreezeMode.auto || manualFreezes.contains(monthKey);
      if (bridged && tokens > 0) {
        tokens--;
        frozen.add(monthKey);
        current++;
        if (current > best) best = current;
      } else {
        current = 0;
      }
    }
    // The current month, if not yet met, is still in progress — no penalty.
    // Fully neutral months are neutral in the same way.

    month = DateTime(month.year, month.month + 1, 1);
  }

  return StreakResult(
    currentStreak: current,
    bestStreak: best,
    tokens: tokens,
    frozenDates: frozen,
    earnEvents: earns,
    completedDays: completedDays,
  );
}

/// Quit-habit replay (v0.6).
///
/// The only event is a relapse. Every day from the quit date is clean unless
/// it was relapsed or paused, so closing the app for a week does not destroy
/// the streak. A relapse resets the current streak but the best is kept;
/// freeze tokens are not part of this model.
StreakResult _replayQuit({
  required DateTime today,
  required DateTime startDate,
  required Set<String> relapses,
  required Set<String> pausedDates,
}) {
  var current = 0;
  var best = 0;
  var cleanDays = 0;

  var day = DateTime(startDate.year, startDate.month, startDate.day);
  final end = DateTime(today.year, today.month, today.day);
  while (!day.isAfter(end)) {
    final key = formatDate(day);
    if (relapses.contains(key)) {
      current = 0;
    } else if (!pausedDates.contains(key)) {
      current++;
      cleanDays++;
      if (current > best) best = current;
    }
    day = nextDay(day);
  }

  return StreakResult(
    currentStreak: current,
    bestStreak: best,
    tokens: 0,
    frozenDates: const {},
    earnEvents: const {},
    completedDays: cleanDays,
  );
}
