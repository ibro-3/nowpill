import '../today/today_view_model.dart';

/// The unchecked habits a guided routine run steps through. [routineId] is
/// a local routine id, or -1 for Unrouted habits.
///
/// Stacking is honoured by a stable topological pass: a habit whose
/// `stackedAfterUuid` names another step runs after it. Cycles (possible
/// via edits or sync merges) break by falling back to dashboard order for
/// the cycle members — the sort always terminates with every step present.
List<TodayHabit> computeRunnerSteps({
  required List<TodayHabit> habits,
  required int routineId,
}) {
  final wanted = routineId < 0 ? null : routineId;
  final steps = [
    for (final item in habits)
      if (!item.checkedToday && item.habit.routineId == wanted) item,
  ];
  return _stackOrdered(steps);
}

List<TodayHabit> _stackOrdered(List<TodayHabit> steps) {
  final byUuid = {for (final s in steps) s.habit.uuid: s};
  final result = <TodayHabit>[];
  final emitted = <String>{};
  final visiting = <String>{};

  void visit(TodayHabit step) {
    final uuid = step.habit.uuid;
    if (emitted.contains(uuid) || visiting.contains(uuid)) return;
    visiting.add(uuid);
    final predecessorUuid = step.habit.stackedAfterUuid;
    final predecessor = predecessorUuid == null
        ? null
        : byUuid[predecessorUuid];
    if (predecessor != null) visit(predecessor);
    visiting.remove(uuid);
    emitted.add(uuid);
    result.add(step);
  }

  for (final step in steps) {
    visit(step);
  }
  return result;
}
