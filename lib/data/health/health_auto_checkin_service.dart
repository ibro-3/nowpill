import '../../core/platform/health_service.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../db/app_database.dart';
import '../repositories/habit_repository.dart';

/// Turns opt-in health data into ordinary check-ins.
///
/// For every active build habit with a [Habit.healthMetric] and a numeric goal,
/// reads today's metric total and checks the habit in (with the amount) when
/// the total reaches the goal. Runs are idempotent and only ever *add* a
/// check-in the streak replay can treat like a manual one; the health data is
/// read on-device and never stored beyond the check-in amount.
///
/// Vacation/skip days are not suppressed: a recorded health total is a real
/// completion, and the streak engine already treats a real check-in on a
/// neutral day as a completion.
class HealthAutoCheckinService {
  HealthAutoCheckinService({
    required this.habits,
    required this.health,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  final HabitRepository habits;
  final HealthService health;
  final DateTime Function() now;

  /// Returns how many check-ins were written.
  Future<int> run() async {
    if (!await health.isSupported) return 0;
    final candidates = (await habits.getAll())
        .where(
          (h) =>
              h.archivedAt == null &&
              h.kind == HabitKind.build &&
              h.healthMetric != null &&
              h.targetAmount != null,
        )
        .toList();
    if (candidates.isEmpty) return 0;

    if (!await health.hasReadAccess()) {
      if (!await health.requestReadAccess()) return 0;
    }

    final today = formatDate(now());
    var written = 0;
    for (final habit in candidates) {
      final value = await health.readToday(habit.healthMetric!);
      final target = habit.targetAmount;
      if (value == null || target == null || value < target) continue;
      final existing = await habits.getCheckinsInRange(habit.id, today, today);
      if (existing.isNotEmpty &&
          (existing.first.amount ?? double.infinity) >= value) {
        continue;
      }
      await habits.checkIn(habit.id, today, amount: value);
      written++;
    }
    return written;
  }
}
