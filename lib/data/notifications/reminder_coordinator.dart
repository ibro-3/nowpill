import 'dart:async';

import 'package:drift/drift.dart' show TableUpdate, UpdateKind;

import '../../core/l10n/service_strings.dart';
import '../../core/settings/app_settings.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../domain/reminder_planner.dart';
import '../../domain/schedule.dart';
import '../../domain/vacation.dart' as vacation_domain;
import '../db/app_database.dart';
import '../repositories/habit_repository.dart';
import 'notification_service.dart';

/// How many upcoming occurrences to keep scheduled per habit.
const int kHabitReminderHorizon = 7;

/// How long after its due time a re-applied stacked prompt is still shown
/// now by a reschedule. Covers the debounced-reschedule case: a prompt
/// scheduled moments ago may have been cancelled by `cancelAll` before it
/// could fire. Older than this, the OS already delivered it (or it is
/// stale), so the pending entry retires silently instead of re-posting.
const Duration _stackedOverdueGrace = Duration(minutes: 2);

/// Keeps OS notifications in sync with the database.
///
/// Rather than hooking every CRUD path, the coordinator watches the habit,
/// check-in, and skip streams and recomputes the full reminder schedule on any
/// change. This covers create/update/delete, check-in (and undo), archive,
/// and replace-all import with a single reactive path.
/// A short debounce coalesces bursts of stream events into one reschedule.
class ReminderCoordinator {
  ReminderCoordinator({
    required this._habits,
    required this._notifications,
    DateTime Function()? clock,
    this._settings,
  }) : _clock = clock ?? DateTime.now;

  final HabitRepository _habits;
  final NotificationService _notifications;
  final DateTime Function() _clock;

  /// Reads the latest briefing times on each reschedule; null (or null
  /// briefing minutes) disables briefings.
  final AppSettings Function()? _settings;

  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _debounce;
  bool _started = false;

  /// Check-in keys (`habitId|date`) seen by the stream listener, used to
  /// detect new completions for habit stacking. The first emission only
  /// seeds the set — historical check-ins must not fire stacked prompts.
  Set<String> _seenCheckins = const {};
  bool _checkinsSeeded = false;

  /// Stacked prompts scheduled for a recent completion, keyed by target
  /// habit id. `rescheduleAll` cancels every pending notification, so
  /// still-valid entries are re-applied after each full reschedule.
  final Map<int, ReminderOccurrence> _pendingStacked = {};

  /// Starts watching the database. Idempotent.
  void start() {
    if (_started) return;
    _started = true;
    _subs.add(_habits.watchAll().listen((_) => _scheduleReschedule()));
    _subs.add(_habits.watchAllCheckins().listen(_onCheckinsChanged));
    _subs.add(_habits.watchAllSkips().listen((_) => _scheduleReschedule()));
    _subs.add(
      _habits.watchVacationPeriods().listen((_) => _scheduleReschedule()),
    );
    _subs.add(
      _habits.watchVacationScopes().listen((_) => _scheduleReschedule()),
    );
    _subs.add(_habits.watchRoutines().listen((_) => _scheduleReschedule()));
    // Initial sync once the first stream events arrive.
    _scheduleReschedule();
  }

  /// Detects newly added check-ins and fires habit stacking for each, then
  /// debounces the usual full reschedule. Removals (undo) never fire.
  void _onCheckinsChanged(List<HabitCheckin> rows) {
    final keys = {for (final c in rows) '${c.habitId}|${c.date}'};
    if (!_checkinsSeeded) {
      _checkinsSeeded = true;
    } else {
      for (final key in keys.difference(_seenCheckins)) {
        final parts = key.split('|');
        // Only today's completions fire stacking. Rows added after launch
        // for past days (replace-all restore, backfills) diff as new but
        // are not fresh completions — prompting for them would carry a
        // past dayKey whose Done payload checks in that past day.
        if (parts[1] == formatDate(_clock())) {
          unawaited(onHabitCheckedIn(int.parse(parts[0]), parts[1]));
        }
      }
    }
    _seenCheckins = keys;
    _scheduleReschedule();
  }

  /// Schedules stacked prompts for every habit stacked after [habitId],
  /// `stackDelayMinutes` after this completion (the coordinator clock).
  ///
  /// No-op for targets already checked in, paused, or skipped on [dayKey],
  /// archived targets, and when notifications are unavailable. Cycles (A after B,
  /// B after A) are allowed: each prompt is driven by a distinct user
  /// check-in and re-firing for the same completion replaces the same
  /// notification id, so nothing loops or duplicates.
  Future<void> onHabitCheckedIn(int habitId, String dayKey) async {
    if (_notifications.isNoOp) return;
    final habits = await _habits.getAll();
    final targets = habits
        .where((h) => h.stackAfterHabitId == habitId && h.archivedAt == null)
        .toList();
    if (targets.isEmpty) return;

    final checkins = await _habits.getAllCheckins();
    final skips = await _habits.getAllSkips();
    final (periods, scopes) = await _loadVacation();
    final completedAt = _clock();
    final day = parseDate(dayKey);

    for (final target in targets) {
      final occ = planStackedReminder(
        targetName: target.name,
        targetHabitId: target.id,
        dayKey: dayKey,
        triggerCompletedAt: completedAt,
        delayMinutes: target.stackDelayMinutes ?? 0,
        targetCheckedDays: {
          for (final c in checkins)
            if (c.habitId == target.id) c.date,
        },
        // Coordinator-side union: skipped days are neutral like paused
        // days (no nag), so they join the paused set here and
        // planStackedReminder's fixed signature stays unchanged.
        targetPausedDays: {
          ...vacation_domain.resolvePausedDates(
            periods: periods,
            scopes: scopes,
            habitUuid: target.uuid,
            routineUuid: target.routineUuid,
            windowStart: day,
            windowEnd: day,
          ),
          for (final s in skips)
            if (s.habitId == target.id) s.date,
        },
      );
      if (occ == null) {
        _pendingStacked.remove(target.id);
        continue;
      }
      _pendingStacked[target.id] = occ;
      await _notifications.scheduleAll([
        occ,
      ], idFor: (_, _) => stackedReminderId(target.id));
    }
  }

  /// Loads vacation periods/scopes as domain objects for pause resolution.
  Future<
    (List<vacation_domain.VacationPeriod>, List<vacation_domain.VacationScope>)
  >
  _loadVacation() async {
    final periods = await _habits.getAllVacationPeriods();
    final scopes = await _habits.getVacationScopes();
    return (
      periods
          .map(
            (p) => vacation_domain.VacationPeriod(
              start: p.startDate,
              end: p.endDate,
              uuid: p.uuid,
              allHabits: p.allHabits,
            ),
          )
          .toList(),
      scopes
          .map(
            (s) => vacation_domain.VacationScope(
              periodUuid: s.periodUuid,
              targetKind: s.targetKind,
              targetUuid: s.targetUuid,
            ),
          )
          .toList(),
    );
  }

  void _scheduleReschedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), rescheduleAll);
  }

  /// Recomputes and replaces every pending reminder from current data.
  Future<void> rescheduleAll() async {
    if (_notifications.isNoOp) return;
    await _notifications.cancelAll();

    final now = _clock();
    final habits = await _habits.getAll();
    final checkins = await _habits.getAllCheckins();
    final periods = await _habits.getAllVacationPeriods();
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
    final scopes = await _habits.getVacationScopes();
    final domainScopes = scopes
        .map(
          (s) => vacation_domain.VacationScope(
            periodUuid: s.periodUuid,
            targetKind: s.targetKind,
            targetUuid: s.targetUuid,
          ),
        )
        .toList();
    // Only the planning horizon needs expanding — reminders never reach
    // beyond a few weeks ahead, so bounds keep the sets tiny.
    final horizonEnd = calendarDayOffset(now, 60);

    final checkedByHabit = <int, Set<String>>{};
    for (final c in checkins) {
      (checkedByHabit[c.habitId] ??= <String>{}).add(c.date);
    }

    final skips = await _habits.getAllSkips();
    final skippedByHabit = <int, Set<String>>{};
    for (final s in skips) {
      (skippedByHabit[s.habitId] ??= <String>{}).add(s.date);
    }

    for (final habit in habits) {
      if (habit.archivedAt != null || habit.reminderTime == null) continue;
      final schedule = scheduleFromFields(
        type: habit.scheduleType,
        weekdays: habit.weekdays,
        targetPerWeek: habit.targetPerWeek,
        intervalDays: habit.intervalDays,
        targetPerMonth: habit.targetPerMonth,
      );
      final occurrences = planHabitReminders(
        habitName: habit.name,
        schedule: schedule,
        reminderTime: habit.reminderTime,
        now: now,
        checkedDays: checkedByHabit[habit.id] ?? const <String>{},
        // Coordinator-side union (see onHabitCheckedIn): skipped days
        // silence reminders exactly like paused days.
        pausedDays: {
          ...vacation_domain.resolvePausedDates(
            periods: domainPeriods,
            scopes: domainScopes,
            habitUuid: habit.uuid,
            routineUuid: habit.routineUuid,
            windowStart: now,
            windowEnd: horizonEnd,
          ),
          ...?skippedByHabit[habit.id],
        },
        count: kHabitReminderHorizon,
        habitId: habit.id,
        anchor: habit.createdAt.toLocal(),
      );
      await _notifications.scheduleAll(
        occurrences,
        idFor: (occ, slot) => habitReminderId(habit.id, slot),
      );
    }

    await _scheduleBriefings(
      now: now,
      habits: habits,
      checkedByHabit: checkedByHabit,
      skippedByHabit: skippedByHabit,
      periods: domainPeriods,
      scopes: domainScopes,
    );
    await _reschedulePendingStacked(
      now: now,
      habits: habits,
      checkedByHabit: checkedByHabit,
      skippedByHabit: skippedByHabit,
      periods: domainPeriods,
      scopes: domainScopes,
    );
  }

  /// Schedules morning/evening briefing summaries for the next
  /// [kHabitReminderHorizon] days at the configured briefing times.
  ///
  /// Known limitation: the "N habits due today" text is computed and baked
  /// in at schedule time — check-ins after scheduling do not update an
  /// already-scheduled briefing (updating it would need a background
  /// isolate just for this). Each reschedule recomputes the counts.
  Future<void> _scheduleBriefings({
    required DateTime now,
    required List<Habit> habits,
    required Map<int, Set<String>> checkedByHabit,
    required Map<int, Set<String>> skippedByHabit,
    required List<vacation_domain.VacationPeriod> periods,
    required List<vacation_domain.VacationScope> scopes,
  }) async {
    final settings = _settings?.call();
    final morning = settings?.briefingMorningMinute;
    final evening = settings?.briefingEveningMinute;
    if (morning == null && evening == null) return;
    if ((morning != null && (morning < 0 || morning > 1439)) ||
        (evening != null && (evening < 0 || evening > 1439))) {
      return;
    }

    final today = DateTime(now.year, now.month, now.day);
    final horizonEnd = calendarDayOffset(today, kHabitReminderHorizon - 1);
    final pausedByHabit = <int, Set<String>>{
      for (final habit in habits)
        habit.id: vacation_domain.resolvePausedDates(
          periods: periods,
          scopes: scopes,
          habitUuid: habit.uuid,
          routineUuid: habit.routineUuid,
          windowStart: today,
          windowEnd: horizonEnd,
        ),
    };
    final countsByDay = <DateTime, int>{};
    for (var offset = 0; offset < kHabitReminderHorizon; offset++) {
      final day = calendarDayOffset(today, offset);
      final key = formatDate(day);
      var count = 0;
      for (final habit in habits) {
        if (habit.archivedAt != null || habit.kind != HabitKind.build) {
          continue;
        }
        final schedule = scheduleFromFields(
          type: habit.scheduleType,
          weekdays: habit.weekdays,
          targetPerWeek: habit.targetPerWeek,
          intervalDays: habit.intervalDays,
          targetPerMonth: habit.targetPerMonth,
        );
        if (!schedule.isDueOn(day, anchor: habit.createdAt.toLocal())) {
          continue;
        }
        if ((checkedByHabit[habit.id] ?? const <String>{}).contains(key)) {
          continue;
        }
        if ((pausedByHabit[habit.id] ?? const <String>{}).contains(key)) {
          continue;
        }
        if ((skippedByHabit[habit.id] ?? const <String>{}).contains(key)) {
          continue;
        }
        count++;
      }
      countsByDay[day] = count;
    }

    for (var offset = 0; offset < kHabitReminderHorizon; offset++) {
      final day = calendarDayOffset(today, offset);
      final count = countsByDay[day] ?? 0;
      if (count <= 0) continue;
      final label = ServiceStrings.current.briefingSummary(count);
      for (final (minutes, evening) in <(int?, bool)>[
        (morning, false),
        (evening, true),
      ]) {
        if (minutes == null) continue;
        final when = DateTime(
          day.year,
          day.month,
          day.day,
          minutes ~/ 60,
          minutes % 60,
        );
        if (!when.isAfter(now)) continue;
        final occ = ReminderOccurrence(
          when: when,
          label: label,
          dayKey: formatDate(day),
          isBriefing: true,
        );
        await _notifications.scheduleAll([
          occ,
        ], idFor: (_, _) => briefingReminderId(offset, evening: evening));
      }
    }
  }

  /// Re-applies stacked prompts scheduled since the last full reschedule
  /// (which cancelled every pending notification), dropping those whose
  /// target has since been checked in, paused, skipped, or archived.
  ///
  /// Finding-2 guards: entries whose dayKey is not today (per the
  /// coordinator clock) retire silently — showing one would re-post
  /// stale or backfill yesterday via its Done payload. An overdue entry
  /// for today is shown now (via `scheduleAll`'s due handling) only
  /// within [_stackedOverdueGrace] of its due time — e.g. a 0-delay one
  /// cancelled by this very reschedule before it could fire; older
  /// overdue entries were already delivered by the OS at their due time
  /// and retire silently instead of re-posting. Shown-now entries are
  /// never kept, so delivered prompts do not linger in pending.
  /// Today's still-future entries are re-applied and kept as before.
  Future<void> _reschedulePendingStacked({
    required DateTime now,
    required List<Habit> habits,
    required Map<int, Set<String>> checkedByHabit,
    required Map<int, Set<String>> skippedByHabit,
    required List<vacation_domain.VacationPeriod> periods,
    required List<vacation_domain.VacationScope> scopes,
  }) async {
    if (_pendingStacked.isEmpty) return;
    // Swap the pending map out up front: prompts added by a concurrent
    // onHabitCheckedIn (while the scheduleAll awaits below are in flight)
    // land in the fresh map and must survive this re-apply. Kept entries
    // are merged back afterwards only for keys that were not concurrently
    // re-added, so a fresher prompt for the same target always wins.
    final snapshot = Map<int, ReminderOccurrence>.from(_pendingStacked);
    _pendingStacked.clear();
    final byId = {for (final h in habits) h.id: h};
    final kept = <int, ReminderOccurrence>{};
    final todayKey = formatDate(now);
    for (final entry in snapshot.entries) {
      final target = byId[entry.key];
      final occ = entry.value;
      final dayKey = occ.dayKey;
      if (target == null || target.archivedAt != null || dayKey == null) {
        continue;
      }
      // Stale (yesterday's or any non-today) prompts retire silently,
      // even inside the grace window below.
      if (dayKey != todayKey) continue;
      if ((checkedByHabit[target.id] ?? const <String>{}).contains(dayKey)) {
        continue;
      }
      if ((skippedByHabit[target.id] ?? const <String>{}).contains(dayKey)) {
        continue;
      }
      final day = parseDate(dayKey);
      final paused = vacation_domain.resolvePausedDates(
        periods: periods,
        scopes: scopes,
        habitUuid: target.uuid,
        routineUuid: target.routineUuid,
        windowStart: day,
        windowEnd: day,
      );
      if (paused.contains(dayKey)) continue;
      if (!occ.when.isAfter(now)) {
        // Just-overdue (within grace): show it now (scheduleAll shows
        // due occurrences immediately) rather than dropping it
        // undelivered. Past grace it was already delivered by the OS
        // at its due time, so retire silently. Either way it is not
        // kept — a shown/retired prompt must not re-post on the next
        // reschedule.
        if (now.difference(occ.when) <= _stackedOverdueGrace) {
          await _notifications.scheduleAll([
            occ,
          ], idFor: (_, _) => stackedReminderId(target.id));
        }
        continue;
      }
      kept[target.id] = occ;
      await _notifications.scheduleAll([
        occ,
      ], idFor: (_, _) => stackedReminderId(target.id));
    }
    for (final entry in kept.entries) {
      _pendingStacked.putIfAbsent(entry.key, () => entry.value);
    }
  }

  /// Stops watching and cancels pending reminders.
  Future<void> dispose() async {
    _debounce?.cancel();
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    _started = false;
    _pendingStacked.clear();
    await _notifications.cancelAll();
    _notifications.dispose();
  }
}

/// Forces drift's stream queries to re-run so the UI picks up writes made by
/// another isolate (e.g. the notification Done action in the background
/// handler, Phase 22). Drift's update notifications are per-connection, so a
/// background write is invisible to the main isolate's streams until nudged.
/// Call on app resume.
void refreshDatabaseStreams(AppDatabase db) {
  try {
    db.notifyUpdates({
      TableUpdate.onTable(db.habits, kind: UpdateKind.update),
      TableUpdate.onTable(db.habitCheckins, kind: UpdateKind.update),
      TableUpdate.onTable(db.habitFreezes, kind: UpdateKind.update),
      TableUpdate.onTable(db.habitRelapses, kind: UpdateKind.update),
      TableUpdate.onTable(db.habitSkips, kind: UpdateKind.update),
      TableUpdate.onTable(db.vacationPeriods, kind: UpdateKind.update),
      TableUpdate.onTable(db.vacationScopes, kind: UpdateKind.update),
      TableUpdate.onTable(db.routines, kind: UpdateKind.update),
    });
  } catch (_) {
    // Guarded: a refresh failure must not break resume.
  }
}
