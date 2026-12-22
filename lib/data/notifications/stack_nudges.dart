import 'package:shared_preferences/shared_preferences.dart';

import '../../core/l10n/service_strings.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../domain/vacation.dart' as vacation_domain;
import '../repositories/habit_repository.dart';
import '../row_views.dart';
import 'notification_service.dart';

/// Reminder-triggered habit stacking (v0.70).
///
/// When a habit that another one is stacked after gets checked in, the
/// stacked habit is nudged immediately instead of waiting for its clock
/// reminder. At most one nudge is shown per stacked habit per day; the
/// [NudgeLedger] remembers the day each habit was already nudged on.

/// Stable notification id for a stack nudge. Above every reminder range
/// (reminders start at 100000, timer ids at 900000/910000).
int stackNudgeNotificationId(int habitId) => 920000 + habitId;

/// Per-day dedupe for stack nudges: the day key a habit was last nudged on.
abstract interface class NudgeLedger {
  bool nudgedOn(int habitId, String dayKey);
  Future<void> markNudged(int habitId, String dayKey);
}

/// [NudgeLedger] over SharedPreferences (`stack_nudge.<habitId>` = dayKey).
///
/// Device-local preferences rather than the database: a nudge is disposable
/// state, and the background isolate can open its own instance.
class PrefsNudgeLedger implements NudgeLedger {
  PrefsNudgeLedger(this._prefs);

  /// Key prefix for every ledger entry; the habit id follows it.
  static const String prefix = 'stack_nudge.';

  final SharedPreferences _prefs;

  String _key(int habitId) => '$prefix$habitId';

  @override
  bool nudgedOn(int habitId, String dayKey) =>
      _prefs.getString(_key(habitId)) == dayKey;

  @override
  Future<void> markNudged(int habitId, String dayKey) async {
    await _prefs.setString(_key(habitId), dayKey);
  }
}

/// Shows one immediate nudge per stacked habit per day and records it.
///
/// A habit is nudged when it is an active build habit with a reminder,
/// stacked after an anchor that is checked in today, itself unchecked and not
/// paused today, and not nudged yet today. Pure query over habits, check-ins
/// and vacations: nothing is written to the database.
Future<void> runStackNudges({
  required HabitRepository habits,
  required NotificationService notifications,
  required NudgeLedger ledger,
  required DateTime now,
}) async {
  final todayKey = formatDate(now);
  final all = await habits.getAll();
  final checkedByHabit = checkedDaysByHabit(await habits.getAllCheckins());
  final byUuid = {for (final habit in all) habit.uuid: habit};
  Set<String> checkedDays(int habitId) =>
      checkedByHabit[habitId] ?? const <String>{};

  final periods = (await habits.getAllVacationPeriods())
      .map((period) => period.domainPeriod)
      .toList();
  final scopes = (await habits.getVacationScopes())
      .map((scope) => scope.domainScope)
      .toList();

  for (final habit in all) {
    if (habit.archivedAt != null || habit.kind != HabitKind.build) continue;
    if (habit.reminderTime == null) continue;
    final anchorUuid = habit.stackedAfterUuid;
    if (anchorUuid == null) continue;
    final anchor = byUuid[anchorUuid];
    if (anchor == null) continue;
    if (checkedDays(habit.id).contains(todayKey)) continue;
    if (!checkedDays(anchor.id).contains(todayKey)) continue;
    if (ledger.nudgedOn(habit.id, todayKey)) continue;
    final paused = vacation_domain.resolvePausedDates(
      periods: periods,
      scopes: scopes,
      habitUuid: habit.uuid,
      routineUuid: habit.routineUuid,
      windowStart: now,
      windowEnd: now,
    );
    if (paused.contains(todayKey)) continue;

    final labels = ServiceStrings.current;
    final shown = await notifications.showNow(
      id: stackNudgeNotificationId(habit.id),
      title: labels.stackNudgeTitle,
      body: labels.stackNudgeBody(anchor.name, habit.name),
    );
    // Only a nudge the platform accepted is spent for the day: a failed show
    // retries on the next run instead of being silently lost.
    if (shown) await ledger.markNudged(habit.id, todayKey);
  }
}
