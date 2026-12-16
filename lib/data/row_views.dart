import '../domain/vacation.dart' as domain;
import 'db/app_database.dart';

/// Domain and grouping views of the row types shared by providers, the
/// reminder coordinator and the widget snapshot.
///
/// The three call sites used to map rows by hand and disagreed (two dropped
/// the period uuid, which silently disabled scoped vacations for reminders
/// and widgets), so the mapping lives here once.
extension VacationPeriodRow on VacationPeriod {
  domain.VacationPeriod get domainPeriod => domain.VacationPeriod(
    start: startDate,
    end: endDate,
    uuid: uuid,
    updatedAt: updatedAt.millisecondsSinceEpoch,
    allHabits: allHabits,
  );
}

extension VacationScopeRow on VacationScope {
  domain.VacationScope get domainScope => domain.VacationScope(
    periodUuid: periodUuid,
    targetKind: targetKind,
    targetUuid: targetUuid,
    uuid: uuid,
    updatedAt: updatedAt.millisecondsSinceEpoch,
  );
}

/// Check-in dates grouped by habit id.
Map<int, Set<String>> checkedDaysByHabit(Iterable<HabitCheckin> checkins) {
  final grouped = <int, Set<String>>{};
  for (final c in checkins) {
    (grouped[c.habitId] ??= <String>{}).add(c.date);
  }
  return grouped;
}

/// Logged amounts grouped by habit id, then date.
Map<int, Map<String, double>> amountsByHabit(Iterable<HabitCheckin> checkins) {
  final grouped = <int, Map<String, double>>{};
  for (final c in checkins) {
    final amount = c.amount;
    if (amount != null) {
      (grouped[c.habitId] ??= <String, double>{})[c.date] = amount;
    }
  }
  return grouped;
}
