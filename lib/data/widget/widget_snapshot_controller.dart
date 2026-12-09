import 'dart:async';

import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../domain/habit_score.dart';
import '../../domain/schedule.dart';
import '../../domain/streak_engine.dart';
import '../../domain/vacation.dart' as vacation_domain;
import '../../features/today/today_view_model.dart';
import '../db/app_database.dart';
import '../repositories/habit_repository.dart';
import 'widget_bridge_service.dart';
import 'widget_snapshot.dart';

/// Keeps the home-screen widget in sync with the database.
///
/// Mirrors the reminder coordinator's reactive pattern: watches the habit
/// and check-in streams, recomputes a [WidgetSnapshot] on any change
/// (debounced), and pushes it through the [WidgetBridgeService]. Covers
/// check-ins, CRUD, and replace-all import automatically.
class WidgetSnapshotController {
  WidgetSnapshotController({
    required this._habits,
    required this._bridge,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final HabitRepository _habits;
  final WidgetBridgeService _bridge;
  final DateTime Function() _clock;

  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _debounce;
  bool _started = false;

  /// Starts watching the database. Idempotent.
  void start() {
    if (_started) return;
    _started = true;
    _subs.add(_habits.watchAll().listen((_) => _scheduleRefresh()));
    _subs.add(_habits.watchAllCheckins().listen((_) => _scheduleRefresh()));
    _subs.add(_habits.watchVacationPeriods().listen((_) => _scheduleRefresh()));
    _subs.add(_habits.watchVacationScopes().listen((_) => _scheduleRefresh()));
    _subs.add(_habits.watchRoutines().listen((_) => _scheduleRefresh()));
    _scheduleRefresh();
  }

  void _scheduleRefresh() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), refresh);
  }

  /// Recomputes the snapshot from current data and pushes it to the widget.
  Future<void> refresh() async {
    await _bridge.update(await compute());
  }

  /// Recomputes the snapshot from current data without pushing it. The
  /// widget-action background isolate uses this to hand the JSON to Kotlin
  /// directly (the headless engine has no widget bridge handler).
  Future<WidgetSnapshot> compute() async {
    final now = _clock();
    final habits = await _habits.getAll();
    final checkins = await _habits.getAllCheckins();
    final periods = await _habits.getAllVacationPeriods();
    final scopes = await _habits.getVacationScopes();
    final domainPeriods = periods
        .map(
          (p) => vacation_domain.VacationPeriod(
            start: p.startDate,
            end: p.endDate,
            uuid: p.uuid,
            allHabits: p.allHabits,
          ),
        )
        .toList();
    final domainScopes = scopes
        .map(
          (s) => vacation_domain.VacationScope(
            periodUuid: s.periodUuid,
            targetKind: s.targetKind,
            targetUuid: s.targetUuid,
          ),
        )
        .toList();

    final active = habits.where((h) => h.archivedAt == null).toList();
    final pausedByHabit = <int, Set<String>>{};
    for (final habit in active) {
      pausedByHabit[habit.id] = vacation_domain.resolvePausedDates(
        periods: domainPeriods,
        scopes: domainScopes,
        habitUuid: habit.uuid,
        routineUuid: habit.routineUuid,
        windowStart: habit.createdAt.toLocal(),
        windowEnd: now,
      );
    }
    final todayKey = formatDate(now);
    final vm = computeTodayViewModel(
      habits: active,
      checkins: checkins,
      now: now,
      pausedHabitIds: {
        for (final entry in pausedByHabit.entries)
          if (entry.value.contains(todayKey)) entry.key,
      },
    );

    // Current streak per active habit (pure replay), for the headline streak.
    final checkedByHabit = <int, Set<String>>{};
    final amountsByHabit = <int, Map<String, double>>{};
    for (final c in checkins) {
      (checkedByHabit[c.habitId] ??= <String>{}).add(c.date);
      if (c.amount != null) {
        (amountsByHabit[c.habitId] ??= <String, double>{})[c.date] = c.amount!;
      }
    }
    final freezes = await _habits.getAllFreezes();
    final freezesByHabit = <int, Set<String>>{};
    for (final f in freezes) {
      (freezesByHabit[f.habitId] ??= <String>{}).add(f.date);
    }
    final relapses = await _habits.getAllRelapses();
    final relapsesByHabit = <int, Set<String>>{};
    for (final r in relapses) {
      (relapsesByHabit[r.habitId] ??= <String>{}).add(r.date);
    }
    final skips = await _habits.getAllSkips();
    final skipsByHabit = <int, Set<String>>{};
    for (final skip in skips) {
      (skipsByHabit[skip.habitId] ??= <String>{}).add(skip.date);
    }
    Set<String> neutralFor(Habit habit) => {
      ...?pausedByHabit[habit.id],
      ...?skipsByHabit[habit.id],
    };

    final schedules = <int, HabitSchedule>{};
    final streaks = <String, int>{};
    var topScore = 0;
    var topScoreName = '';
    for (final habit in active) {
      final schedule = schedules[habit.id] = scheduleFromFields(
        type: habit.scheduleType,
        weekdays: habit.weekdays,
        targetPerWeek: habit.targetPerWeek,
        intervalDays: habit.intervalDays,
        monthDays: habit.monthDay == null ? null : [habit.monthDay!],
        endDate: habit.endDate == null ? null : parseDate(habit.endDate!),
        anchorDate: habit.createdAt.toLocal(),
      );
      final neutral = neutralFor(habit);
      final result = replayStreak(
        schedule: schedule,
        checkins: checkedByHabit[habit.id] ?? const <String>{},
        today: now,
        startDate: habit.createdAt.toLocal(),
        freezeMode: habit.freezeMode,
        manualFreezes: freezesByHabit[habit.id] ?? const <String>{},
        targetAmount: habit.targetAmount,
        amounts: amountsByHabit[habit.id] ?? const <String, double>{},
        kind: habit.kind,
        relapses: relapsesByHabit[habit.id] ?? const <String>{},
        pausedDates: neutral,
        goalMode: habit.goalMode,
      );
      streaks[habit.name] = result.currentStreak;

      final score = replayHabitScore(
        schedule: schedule,
        checkins: checkedByHabit[habit.id] ?? const <String>{},
        today: now,
        startDate: habit.createdAt.toLocal(),
        targetAmount: habit.targetAmount,
        amounts: amountsByHabit[habit.id] ?? const <String, double>{},
        pausedDates: neutral,
        frozenDates: result.frozenDates,
        kind: habit.kind,
        relapses: relapsesByHabit[habit.id] ?? const <String>{},
        goalMode: habit.goalMode,
      );
      if (score.score > topScore) {
        topScore = score.score.round();
        topScoreName = habit.name;
      }
    }

    // Trailing 35-day heatmap window (oldest first, today last).
    final recentDays = <WidgetDay>[];
    for (var offset = 34; offset >= 0; offset--) {
      final day = DateTime(now.year, now.month, now.day - offset);
      final key = formatDate(day);
      var total = 0;
      var done = 0;
      for (final habit in active) {
        if (habit.kind == HabitKind.quit) continue;
        if (neutralFor(habit).contains(key)) continue;
        final schedule = schedules[habit.id];
        if (schedule == null || !schedule.isDueOn(day)) continue;
        total++;
        if ((checkedByHabit[habit.id] ?? const <String>{}).contains(key)) {
          done++;
        }
      }
      recentDays.add(WidgetDay(dateKey: key, done: done, total: total));
    }

    return buildWidgetSnapshot(
      vm: vm,
      streaksByHabitName: streaks,
      dateKey: formatDate(now),
      now: now,
      recentDays: recentDays,
      topScore: topScore,
      topScoreHabitName: topScoreName,
    );
  }

  /// Stops watching.
  Future<void> dispose() async {
    _debounce?.cancel();
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    _started = false;
  }
}
