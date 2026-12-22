import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/app_format.dart';
import '../../core/layout/app_breakpoints.dart';
import '../../core/motion/ambient_loops.dart';
import '../../core/motion/shape_morph.dart';
import '../../core/motion/spring_entrance.dart';
import '../../core/platform/haptics.dart';
import '../../core/platform/logged_async_value.dart';
import '../../core/router/app_router.dart';
import '../../core/router/route_query.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_surfaces.dart';
import '../../core/widgets/check_pill.dart';
import '../../core/widgets/rolling_number.dart';
import '../../data/achievements/milestone_service.dart';
import '../../data/db/app_database.dart';
import '../../data/habit_schedules.dart';
import '../../data/repositories/providers.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../domain/streak_engine.dart';
import '../../l10n/generated/app_localizations.dart';
import '../habits/habit_icons.dart';
import '../habits/habit_providers.dart';
import '../habits/mood_sheet.dart';
import '../habits/relapse_sheet.dart';
import '../habits/widgets/habit_card.dart';
import '../habits/widgets/habit_timer_sheet.dart';
import '../habits/widgets/habit_week_strip.dart';
import '../habits/widgets/milestone_ceremony.dart';
import '../shell/feature_placeholders.dart';
import 'selected_day.dart';
import 'today_providers.dart';
import 'today_view_model.dart';
import 'widgets/amount_pill.dart';
import 'widgets/confetti_overlay.dart';
import 'widgets/day_timeline.dart';
import 'widgets/day_wrap_up_sheet.dart';
import 'widgets/floating_pills.dart';
import 'widgets/today_progress_ring.dart';
import 'widgets/up_next_card.dart';

/// The Today dashboard: greeting + progress ring, then habits due → quit
/// habits → done-today, with an all-done celebration. Creation lives on the
/// Habits tab's FAB.
class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({
    this.clock,
    this.initialRunner = false,
    this.initialRoutineId,
    super.key,
  });

  /// Optional clock override for tests; defaults to [DateTime.now].
  final DateTime Function()? clock;

  /// Set by `?runner=1` (launcher shortcut / deep link / routine widget):
  /// start the routine runner as soon as the dashboard is ready.
  final bool initialRunner;

  /// Set by `?routine=<id>` next to `runner=1`: run that routine instead of
  /// the next habit's routine.
  final int? initialRoutineId;

  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen> {
  int _confettiToken = 0;
  bool _wasAllDone = false;
  bool _showPaused = false;

  /// Streak milestone last celebrated in this tab session (0 = none).
  int _milestone = 0;
  String? _milestoneHabitName;

  @override
  void initState() {
    super.initState();
    // The evening wrap-up offers itself once the dashboard is on screen; the
    // sheet owns the hour/once-a-day/enabled checks.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(DayWrapUpSheet.maybeShow(context, ref, clock: widget.clock));
    });
    if (widget.initialRunner) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _startRunnerFromQuery();
      });
    }
  }

  @override
  void didUpdateWidget(covariant TodayScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The shell keeps page state, so a foreground deep link updates the URL
    // and rebuilds this widget instead of recreating it.
    if (widget.initialRunner &&
        (!oldWidget.initialRunner ||
            oldWidget.initialRoutineId != widget.initialRoutineId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _startRunnerFromQuery();
      });
    }
  }

  /// Handles `?runner=1` from the launcher shortcut or a deep link: start the
  /// runner for the requested routine (or the next habit's routine) when there
  /// is one, otherwise route to that routine's habit list.
  void _startRunnerFromQuery() {
    final routineId = widget.initialRoutineId;
    // Clear the one-shot query first: RouteQuery.replace replaces the top
    // page, so running it after a push would discard the runner itself.
    RouteQuery.replace(context, updates: {'runner': null, 'routine': null});
    final vm = ref.read(todayViewModelProvider);
    if (vm.habits.isEmpty) {
      // Cold start: the database stream may not have delivered yet. Wait for
      // the first non-empty view model instead of giving up on frame one.
      late final ProviderSubscription<TodayViewModel> sub;
      sub = ref.listenManual(todayViewModelProvider, (previous, next) {
        if (next.habits.isEmpty) return;
        sub.close();
        if (mounted) _openRunner(next, routineId: routineId);
      });
      return;
    }
    _openRunner(vm, routineId: routineId);
  }

  void _openRunner(TodayViewModel vm, {int? routineId}) {
    if (routineId != null) {
      final remaining = vm.habits
          .where((h) => !h.checkedToday && h.habit.routineId == routineId)
          .length;
      if (remaining >= 2) {
        context.pushNamed(
          AppRouteNames.routineRunner,
          pathParameters: {'routineId': '$routineId'},
        );
      } else {
        // Stale widget snapshot or a nearly finished routine: honor the
        // launched routine instead of silently running a different one.
        context.go('/habits?routine=$routineId');
      }
      return;
    }
    final entry = _runnerEntry(vm, ref.read(upNextItemProvider) ?? vm.upNext);
    if (entry != null) {
      context.pushNamed(
        AppRouteNames.routineRunner,
        pathParameters: {'routineId': '${entry.routineId}'},
      );
    } else {
      M3ESnackbar.show(
        context,
        message: AppLocalizations.of(context).runnerNothingToRun,
      );
    }
  }

  /// The day the dashboard is showing (real today unless the user picked one).
  DateTime get _selectedDay => ref.read(selectedDayValueProvider);

  /// Banner copy reflects the period's scope (v0.7).
  String _vacationBannerMessage(
    VacationPeriod? period,
    List<VacationScope> scopes,
  ) {
    final l10n = AppLocalizations.of(context);
    if (period == null || period.allHabits) return l10n.vacationBanner;
    final routines =
        ref.read(allRoutinesProvider).loggedValue ?? const <Routine>[];
    final habits =
        ref.read(activeHabitsProvider).loggedValue ?? const <Habit>[];
    final names = <String>[];
    for (final scope in scopes) {
      if (scope.periodUuid != period.uuid) continue;
      if (scope.targetKind == VacationTargetKind.routine) {
        final routine = routines.cast<Routine?>().firstWhere(
          (r) => r?.uuid == scope.targetUuid,
          orElse: () => null,
        );
        if (routine != null) names.add(routine.name);
      } else {
        final habit = habits.cast<Habit?>().firstWhere(
          (h) => h?.uuid == scope.targetUuid,
          orElse: () => null,
        );
        if (habit != null) names.add(habit.name);
      }
    }
    return names.isEmpty
        ? l10n.vacationBanner
        : l10n.vacationSummarySome(names.join(', '));
  }

  Future<void> _logRelapse(int habitId) async {
    if (!ref.read(isViewingTodayProvider)) return;
    final note = await showRelapseDialog(context);
    if (note == null) return;
    // Logging a relapse is a destructive confirm: it resets a streak.
    ref.read(hapticsProvider).medium();
    await ref
        .read(habitRepositoryProvider)
        .logRelapse(
          habitId,
          formatDate(_selectedDay),
          note: note.isEmpty ? null : note,
        );
    if (!mounted) return;
    M3ESnackbar.show(
      context,
      message: AppLocalizations.of(context).relapseLogged,
    );
  }

  Future<void> _toggleHabit(TodayHabit item) async {
    if (!ref.read(isViewingTodayProvider)) return;
    final repo = ref.read(habitRepositoryProvider);
    final today = formatDate(_selectedDay);
    if (item.checkedToday) {
      await repo.removeCheckIn(item.habit.id, today);
      // Undoing the check-in clears the ceremony; the milestone itself stays
      // consumed so it cannot fire twice.
      if (mounted) setState(() => _milestone = 0);
    } else {
      await repo.checkIn(item.habit.id, today);
      await _celebrateIfMilestone(item);
    }
  }

  /// Week-strip tap on a past day: toggles a full check-in, like the heatmap's
  /// auto mode. Only while viewing today; browsing another day stays read-only.
  Future<void> _backfillDay(TodayHabit item, DateTime day) async {
    if (!ref.read(isViewingTodayProvider)) return;
    final repo = ref.read(habitRepositoryProvider);
    final key = formatDate(day);
    final checkins =
        ref.read(checkinsByHabitProvider)[item.habit.id] ?? const [];
    if (checkins.any((c) => c.date == key)) {
      await repo.removeCheckIn(item.habit.id, key);
      return;
    }
    await repo.checkIn(item.habit.id, key, amount: item.targetAmount);
  }

  /// Fires the one-shot milestone ceremony when a check-in completes a
  /// 7/30/100/365-day streak. The persisted flag makes it fire only once.
  Future<void> _celebrateIfMilestone(TodayHabit item) async {
    // The derived provider may still hold the pre-check-in stream value, so
    // replay from freshly read rows instead of waiting for a stream tick.
    final habit = item.habit;
    final repo = ref.read(habitRepositoryProvider);
    final checkins = await repo.getCheckins(habit.id);
    final freezes = await repo.getFreezes(habit.id);
    final relapses = await repo.getRelapses(habit.id);
    final paused = ref.read(
      neutralDaysProvider((
        start: habit.createdAt.toLocal(),
        habitUuid: habit.uuid,
        routineUuid: habit.routineUuid,
      )),
    );
    final streak = replayStreak(
      schedule: habit.schedule,
      checkins: checkins.map((c) => c.date).toSet(),
      today: _selectedDay,
      startDate: habit.createdAt.toLocal(),
      freezeMode: habit.freezeMode,
      manualFreezes: freezes.map((f) => f.date).toSet(),
      targetAmount: habit.targetAmount,
      amounts: {
        for (final c in checkins)
          if (c.amount != null) c.date: c.amount!,
      },
      kind: habit.kind,
      relapses: relapses.map((r) => r.date).toSet(),
      pausedDates: paused,
      goalMode: habit.goalMode,
    ).currentStreak;
    final milestone = await MilestoneService.consume(habit.uuid, streak);
    if (milestone == null || !mounted) return;
    setState(() {
      _milestone = milestone;
      _milestoneHabitName = item.habit.name;
    });
  }

  /// Logs one more unit toward a measurable habit's daily goal. Reaching the
  /// goal counts as the day's check-in (streak); partial progress is UI-only.
  Future<void> _addAmount(TodayHabit item) async {
    if (!ref.read(isViewingTodayProvider)) return;
    final repo = ref.read(habitRepositoryProvider);
    final today = formatDate(_selectedDay);
    final target = item.targetAmount ?? 1;
    final next = (item.amountToday ?? 0) + 1;
    await repo.checkIn(item.habit.id, today, amount: next);
    ref.read(hapticsProvider).light();
    if (next >= target) await _celebrateIfMilestone(item);
  }

  /// Removes one logged unit; dropping to zero clears the day's check-in.
  Future<void> _removeAmount(TodayHabit item) async {
    if (!ref.read(isViewingTodayProvider)) return;
    final repo = ref.read(habitRepositoryProvider);
    final today = formatDate(_selectedDay);
    final next = (item.amountToday ?? 0) - 1;
    if (next <= 0) {
      await repo.removeCheckIn(item.habit.id, today);
    } else {
      await repo.checkIn(item.habit.id, today, amount: next);
    }
  }

  /// Exact-amount entry: saves the sheet's value as the day's check-in (0
  /// clears it) and celebrates when the goal is reached.
  Future<void> _openAmountEntry(TodayHabit item) async {
    if (!ref.read(isViewingTodayProvider)) return;
    final target = item.targetAmount ?? 1;
    // Pin the day before awaiting: the sheet may stay open while the user
    // browses to another day, and the save must land on the day it was for.
    final today = formatDate(_selectedDay);
    final value = await showAmountEntrySheet(
      context,
      habitName: item.habit.name,
      initial: item.amountToday ?? 0,
      target: target,
    );
    if (value == null || !mounted) return;
    final repo = ref.read(habitRepositoryProvider);
    if (value <= 0) {
      await repo.removeCheckIn(item.habit.id, today);
    } else {
      await repo.checkIn(item.habit.id, today, amount: value);
      if (value >= target) await _celebrateIfMilestone(item);
    }
  }

  /// Up Next pill: classic habits toggle like their tile; measurable habits
  /// complete the numeric goal (a bare check-in would hide the amount).
  Future<void> _toggleUpNext(TodayHabit item) async {
    if (item.targetAmount != null) {
      await _completeGoal(item);
    } else {
      await _toggleHabit(item);
    }
  }

  /// Routine-runner entry for the Up Next card: offered only when the next
  /// habit belongs to a routine with at least two habits still to do.
  ({int routineId, String label})? _runnerEntry(
    TodayViewModel vm,
    TodayHabit? upNext,
  ) {
    final routineId = upNext?.habit.routineId;
    if (upNext == null || routineId == null) return null;
    final remaining = vm.habits
        .where((h) => !h.checkedToday && h.habit.routineId == routineId)
        .length;
    if (remaining < 2) return null;
    return (
      routineId: routineId,
      label: AppLocalizations.of(context).runRoutine,
    );
  }

  /// Swipe-left on an unchecked row: skip today (planned-neutral, like a
  /// vacation day) with an Undo snackbar.
  Future<void> _skipHabit(TodayHabit item) async {
    if (!ref.read(isViewingTodayProvider)) return;
    final repo = ref.read(habitRepositoryProvider);
    final dayKey = formatDate(_selectedDay);
    await repo.skipDay(item.habit.id, dayKey);
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    M3ESnackbar.show(
      context,
      message: l10n.daySkipped,
      actionLabel: l10n.undo,
      duration: const Duration(seconds: 8),
      onAction: () async => repo.unskipDay(item.habit.id, dayKey),
    );
  }

  /// Long-press on a checked tile: optionally record/clear today's mood.
  Future<void> _pickMood(TodayHabit item) async {
    if (!item.checkedToday) return;
    final repo = ref.read(habitRepositoryProvider);
    final dayKey = formatDate(_selectedDay);
    final rows = await repo.getCheckins(item.habit.id);
    final current = rows.where((r) => r.date == dayKey).firstOrNull?.mood;
    if (!mounted) return;
    final choice = await showMoodDialog(context, currentMood: current);
    if (choice == null || !mounted) return;
    await repo.setCheckinMood(
      item.habit.id,
      dayKey,
      choice == 0 ? null : choice,
    );
  }

  /// Predecessor name for the Up Next card's stacking label: the habit this
  /// one is stacked after, when it is still due and unchecked today.
  String? _stackedAfterName(TodayViewModel vm, TodayHabit? upNext) {
    final predecessorUuid = upNext?.habit.stackedAfterUuid;
    if (predecessorUuid == null) return null;
    for (final item in vm.habits) {
      if (item.habit.uuid == predecessorUuid && !item.checkedToday) {
        return item.habit.name;
      }
    }
    return null;
  }

  /// Marks a measurable habit's goal fully met (or clears it when done).
  Future<void> _completeGoal(TodayHabit item) async {
    if (!ref.read(isViewingTodayProvider)) return;
    final repo = ref.read(habitRepositoryProvider);
    final today = formatDate(_selectedDay);
    if (item.checkedToday) {
      await repo.removeCheckIn(item.habit.id, today);
    } else {
      await repo.checkIn(item.habit.id, today, amount: item.targetAmount);
      await _celebrateIfMilestone(item);
    }
  }

  /// One dashboard habit row: swipe to check or skip, pill to act,
  /// long-press a checked row for mood.
  ///
  /// [onCheck] is the timeline's check action for open rows; the done list
  /// keeps the default undo behavior. [interactive] is false while browsing
  /// another day: the row shows state only, with no swipe or pill.
  Widget _habitRow(
    TodayHabit item, {
    VoidCallback? onCheck,
    required bool interactive,
  }) {
    final theme = M3ETheme.of(context);
    final color = Color(item.habit.color);
    final toggle = onCheck ?? () => _toggleHabit(item);
    // Unchecked rows only: start-to-end (directional, so RTL mirrors) checks
    // in; end-to-start skips today. A committed swipe runs the same callback
    // as the pill and the row stays to re-sort into Done (or into the
    // paused disclosure).
    return Dismissible(
      key: ValueKey('today-swipe-${item.habit.id}'),
      direction: item.checkedToday || !interactive
          ? DismissDirection.none
          : DismissDirection.horizontal,
      confirmDismiss: (direction) async {
        final haptics = ref.read(hapticsProvider);
        if (direction == DismissDirection.endToStart) {
          haptics.selection();
          await _skipHabit(item);
        } else if (item.targetAmount != null) {
          haptics.light();
          await _completeGoal(item);
        } else {
          haptics.light();
          await _toggleHabit(item);
        }
        return false;
      },
      secondaryBackground: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: 20),
        decoration: BoxDecoration(
          color: AppSurfaces.tint(theme.colorScheme, color),
          borderRadius: BorderRadius.circular(AppShape.card),
        ),
        child: Icon(
          M3EIcons.skip_next,
          color: AppSurfaces.graphic(theme.colorScheme, color),
        ),
      ),
      background: Container(
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsetsDirectional.only(start: 20),
        decoration: BoxDecoration(
          color: AppSurfaces.tint(theme.colorScheme, color),
          borderRadius: BorderRadius.circular(AppShape.card),
        ),
        child: Icon(
          M3EIcons.check,
          color: AppSurfaces.graphic(theme.colorScheme, color),
        ),
      ),
      child: _TodayHabitTile(
        key: ValueKey('today-habit-${item.habit.id}'),
        item: item,
        interactive: interactive,
        anchor: ref.watch(selectedDayValueProvider),
        onSelectDay: (day) => _backfillDay(item, day),
        onToggle: toggle,
        onAddAmount: () => _addAmount(item),
        onRemoveAmount: () => _removeAmount(item),
        onCompleteGoal: () => _completeGoal(item),
        onOpenEntry: () => _openAmountEntry(item),
        onLongPress: interactive && item.checkedToday
            ? () => _pickMood(item)
            : null,
        clock: widget.clock,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final selectedDay = ref.watch(selectedDayValueProvider);
    // Browsing another day is read-only: hide every check-in control.
    final interactive = ref.watch(isViewingTodayProvider);
    final vm = ref.watch(todayViewModelProvider);
    // Context-aware next habit (reminder due, stacked step, at-risk streak);
    // the view model's plain first-unchecked rule is the fallback.
    final upNext = ref.watch(upNextItemProvider) ?? vm.upNext;
    final periods =
        ref.watch(vacationPeriodsProvider).loggedValue ??
        const <VacationPeriod>[];
    final scopes =
        ref.watch(vacationScopesProvider).loggedValue ??
        const <VacationScope>[];
    final todayKey = formatDate(selectedDay);
    final activePeriod = periods.cast<VacationPeriod?>().firstWhere(
      (p) =>
          p != null &&
          p.startDate.compareTo(todayKey) <= 0 &&
          todayKey.compareTo(p.endDate) <= 0,
      orElse: () => null,
    );
    final onVacation = activePeriod != null;
    final allHabits =
        ref.watch(activeHabitsProvider).loggedValue ?? const <Habit>[];
    final pausedIds = ref.watch(pausedTodayHabitIdsProvider);
    final pausedHabits = allHabits
        .where((h) => pausedIds.contains(h.id))
        .toList();
    final quitHabits = allHabits
        .where((h) => h.kind == HabitKind.quit && !pausedIds.contains(h.id))
        .toList();
    final runnerEntry = _runnerEntry(vm, upNext);
    final openHabits = vm.habits.where((item) => !item.checkedToday).toList();
    final doneHabits = vm.habits.where((item) => item.checkedToday).toList();
    final openById = {for (final item in openHabits) item.habit.id: item};
    final timelineSections = buildTimeline([
      for (final item in openHabits) item.habit,
    ], vm.reminderMinutes);

    // Fire the celebration once per transition into the all-done state.
    if (vm.allDone && !_wasAllDone) {
      _confettiToken++;
      ref.read(hapticsProvider).medium();
    }
    _wasAllDone = vm.allDone;

    final now = (widget.clock ?? DateTime.now)();
    return Scaffold(
      // The shell paints the shared ambient backdrop behind the branch.
      backgroundColor: Colors.transparent,
      body: LayoutBuilder(
        builder: (context, constraints) => Stack(
          children: [
            // While hero #2 is up, the dashboard behind it must not keep
            // keyboard focus: the ceremony is the only interactive surface.
            ExcludeFocus(
              excluding: _milestone > 0,
              child: Column(
                children: [
                  Expanded(
                    child: CustomScrollView(
                      slivers: [
                        // One line of chrome: the date lives in the header
                        // card with the greeting, not in the app bar.
                        M3EAppBar.sliver(
                          titleText: l10n.navToday,
                          variant: M3EAppBarVariant.small,
                          actions: const [SearchAction(), SettingsAction()],
                        ),
                        // M3 layout-grid margins: 16dp compact, 24dp from the
                        // medium breakpoint the shell uses for its nav rail.
                        SliverPadding(
                          padding: EdgeInsets.symmetric(
                            horizontal: AppBreakpoints.margin(
                              constraints.maxWidth,
                            ),
                          ),
                          sliver: SliverList(
                            delegate: SliverChildListDelegate([
                              _Header(
                                vm: vm,
                                theme: theme,
                                now: now,
                                date: selectedDay,
                              ),
                              const SizedBox(height: 20),
                              if (interactive && upNext != null) ...[
                                SpringEntrance(
                                  key: ValueKey('up-next-${upNext.habit.id}'),
                                  index: 0,
                                  rise: 12,
                                  child: UpNextCard(
                                    item: upNext,
                                    onRunRoutine: runnerEntry == null
                                        ? null
                                        : () => context.pushNamed(
                                            AppRouteNames.routineRunner,
                                            pathParameters: {
                                              'routineId':
                                                  '${runnerEntry.routineId}',
                                            },
                                          ),
                                    runRoutineLabel: runnerEntry?.label,
                                    stackedAfterName: _stackedAfterName(
                                      vm,
                                      upNext,
                                    ),
                                    onToggle: () => _toggleUpNext(upNext),
                                    onTap: () => context.pushNamed(
                                      AppRouteNames.habitDetail,
                                      pathParameters: {
                                        'id': '${upNext.habit.id}',
                                      },
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                              ],
                              if (onVacation) ...[
                                _VacationBanner(
                                  theme: theme,
                                  message: _vacationBannerMessage(
                                    activePeriod,
                                    scopes,
                                  ),
                                ),
                                const SizedBox(height: 16),
                              ],
                              if (vm.total == 0 && quitHabits.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 32),
                                  // Creation lives on the Habits tab's FAB; a
                                  // second create target here would duplicate
                                  // the same primary action for assistive tech.
                                  child: FloatingPills(
                                    icon: M3EIcons.wb_twilight,
                                    message: l10n.todayEmpty,
                                  ),
                                )
                              else ...[
                                if (vm.allDone) ...[
                                  SpringEntrance(
                                    key: const ValueKey(
                                      'today-all-done-banner',
                                    ),
                                    index: 0,
                                    rise: 12,
                                    child: _AllDoneBanner(theme: theme),
                                  ),
                                  const SizedBox(height: 16),
                                ],
                                if (vm.habits.isNotEmpty) ...[
                                  _entrancedSection(0, 'habits', [
                                    DayTimeline(
                                      sections: timelineSections,
                                      onCheck: (habit) =>
                                          _toggleUpNext(openById[habit.id]!),
                                      itemBuilder: (context, habit, onCheck) =>
                                          _habitRow(
                                            openById[habit.id]!,
                                            onCheck: onCheck,
                                            interactive: interactive,
                                          ),
                                    ),
                                    // Done today stays at the bottom of the
                                    // section so undo and mood stay reachable.
                                    for (final item in doneHabits)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 8,
                                        ),
                                        child: _habitRow(
                                          item,
                                          interactive: interactive,
                                        ),
                                      ),
                                    const SizedBox(height: 12),
                                  ]),
                                ],
                                if (quitHabits.isNotEmpty) ...[
                                  _entrancedSection(1, 'quit', [
                                    _SectionHeader(
                                      title: l10n.kindQuit,
                                      count: quitHabits.length,
                                      color: theme.colorScheme.tertiary,
                                      theme: theme,
                                    ),
                                    for (final habit in quitHabits)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 8,
                                        ),
                                        child: HabitCard(
                                          key: ValueKey(
                                            'today-quit-${habit.id}',
                                          ),
                                          habit: habit,
                                          onTap: () => context.pushNamed(
                                            AppRouteNames.habitDetail,
                                            pathParameters: {
                                              'id': '${habit.id}',
                                            },
                                          ),
                                          onCheckIn: () {},
                                          onLogRelapse: () =>
                                              _logRelapse(habit.id),
                                          showAction: interactive,
                                        ),
                                      ),
                                    const SizedBox(height: 12),
                                  ]),
                                ],
                                if (pausedHabits.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  Semantics(
                                    button: true,
                                    label: l10n.a11yExpandPaused,
                                    child: ListTile(
                                      key: const ValueKey(
                                        'today-paused-disclosure',
                                      ),
                                      leading: Icon(
                                        M3EIcons.beach_access,
                                        color: theme.colorScheme.primary,
                                      ),
                                      title: Text(
                                        l10n.todayPausedCount(
                                          pausedHabits.length,
                                        ),
                                      ),
                                      trailing: Icon(
                                        _showPaused
                                            ? M3EIcons.expand_less
                                            : M3EIcons.expand_more,
                                      ),
                                      onTap: () => setState(
                                        () => _showPaused = !_showPaused,
                                      ),
                                    ),
                                  ),
                                  if (_showPaused)
                                    for (final habit in pausedHabits)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 8,
                                        ),
                                        child: ListTile(
                                          key: ValueKey(
                                            'today-paused-${habit.id}',
                                          ),
                                          leading: Icon(
                                            habitIconForKey(habit.iconKey),
                                            // Raw brand colors are ~1.7-2.4:1 on
                                            // surface; a role color meets 3:1.
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                          title: Text(habit.name),
                                          subtitle: Text(l10n.todayPaused),
                                        ),
                                      ),
                                ],
                              ],
                            ]),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Positioned.fill(
              child: ConfettiOverlay(
                playToken: _confettiToken,
                colors: celebrationColors(
                  theme.colorScheme.primary,
                  theme.colorScheme.tertiary,
                ),
              ),
            ),
            // Hero #2: the milestone ceremony sits above the dashboard (and
            // above the all-done confetti) until dismissed. Undo clears
            // [_milestone], which removes it.
            if (_milestone > 0)
              Positioned.fill(
                child: MilestoneCeremony(
                  key: ValueKey('today-milestone-ceremony-$_milestone'),
                  days: _milestone,
                  habitName: _milestoneHabitName ?? '',
                  onDismiss: () => setState(() => _milestone = 0),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Wraps one dashboard section in a bounded spring entrance. Index is fixed
/// per section (not by position) so state persists when other sections appear
/// or disappear as data changes.
Widget _entrancedSection(int index, String name, List<Widget> children) {
  return SpringEntrance(
    key: ValueKey('today-section-$name'),
    index: index,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

/// Date label used as the large flexible app bar's subtitle. An intl skeleton
/// The time-of-day greeting for [hour] (0–23), in NowPill's voice.
///
/// Pure so the widget test can pin any hour through [TodayScreen.clock].
String _greetingForHour(AppLocalizations l10n, int hour) {
  if (hour < 5) return l10n.greetingUpLate;
  if (hour < 12) return l10n.greetingMorning;
  if (hour < 17) return l10n.greetingAfternoon;
  if (hour < 22) return l10n.greetingEvening;
  return l10n.greetingWindingDown;
}

/// The dashboard hero: greeting with the date, progress copy, and the spring
/// ring. The app bar carries only the page title, so this block owns the day.
class _Header extends StatelessWidget {
  const _Header({
    required this.vm,
    required this.theme,
    required this.now,
    required this.date,
  });

  final TodayViewModel vm;
  final M3EThemeData theme;

  /// Real clock, used for the time-of-day greeting.
  final DateTime now;

  /// The selected day, used for the date label.
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final greeting = _greetingForHour(l10n, now.hour);
    // Keep the ring on the trailing edge at every width; the greeting wraps in
    // the Expanded column instead. Cap the diameter to a share of the card's
    // content width. M3 circular indicators top out at 240dp.
    // From M3: cards use a 12dp corner radius and 16dp left/right padding
    // (containment.md). My design decision: match that with 16dp top/bottom.
    return M3ECard(
      variant: M3ECardVariant.filled,
      padding: const EdgeInsets.all(16),
      // Let the card grow with text that scales up to 2x on a small phone.
      expanded: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1.0);
          final stacked = textScale > 1.3 || constraints.maxWidth < 360;
          final maxRing = math.min(
            240.0,
            constraints.maxWidth * (stacked ? 0.5 : 0.45),
          );
          final ringSize = math.max(96.0, math.min(96 * textScale, maxRing));
          final copy = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Greeting is the hero line; the date rides beside it and wraps
              // under it at large text scales.
              Wrap(
                spacing: 8,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    greeting,
                    style: theme.typography.emphasized.headlineSmall.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  Text(
                    AppFormat.weekdayDay(date, locale),
                    style: theme.typography.baseline.titleSmall.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                vm.total == 0
                    ? l10n.todayClearDay
                    : vm.allDone
                    ? l10n.todayAllDoneSubtitle
                    : l10n.todayProgress(vm.remaining, vm.done),
                style: theme.typography.baseline.bodyMedium.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          );
          final ring = TodayProgressRing(
            progress: vm.progress,
            done: vm.done,
            total: vm.total,
            celebrate: vm.allDone,
            size: ringSize,
            // The progress line beside the ring already says it in words.
            showCenterLabel: false,
          );
          return Row(
            children: [
              Expanded(child: copy),
              const SizedBox(width: 12),
              ring,
            ],
          );
        },
      ),
    );
  }
}

class _VacationBanner extends StatelessWidget {
  const _VacationBanner({required this.theme, required this.message});

  final M3EThemeData theme;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: message,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: theme.colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(AppShape.heroIncreased),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            M3EShapeContainer(
              kind: M3EShapeKind.cookie6Sided,
              width: 40,
              height: 40,
              color: theme.colorScheme.primary,
              child: Icon(
                M3EIcons.beach_access,
                size: 20,
                color: theme.colorScheme.onPrimary,
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                message,
                style: theme.typography.emphasized.titleMedium.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AllDoneBanner extends StatelessWidget {
  const _AllDoneBanner({required this.theme});

  final M3EThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(AppShape.heroIncreased),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          M3EShapeContainer(
            kind: M3EShapeKind.softBurst,
            width: 40,
            height: 40,
            color: theme.colorScheme.tertiary,
            child: Icon(
              M3EIcons.celebration,
              size: 20,
              color: theme.colorScheme.onTertiary,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              AppLocalizations.of(context).allDoneBanner,
              style: theme.typography.emphasized.titleMedium.copyWith(
                color: theme.colorScheme.onTertiaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.count,
    required this.color,
    required this.theme,
  });

  final String title;
  final int count;
  final Color color;
  final M3EThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          // M3 shape tension: a short rectangular accent against rounded rows
          // marks the section without putting a decorative shape behind text.
          ExcludeSemantics(
            child: Container(
              width: 6,
              height: 18,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(AppShape.xsmall),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            title,
            style: theme.typography.emphasized.titleSmall.copyWith(
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(AppShape.pill),
            ),
            child: Text(
              '$count',
              style: theme.typography.emphasized.labelSmall.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact habit row for the dashboard: icon cookie, name, streak odometer,
/// and the signature check-pill. Measurable habits get one amount pill that
/// logs units, opens exact entry on long-press, and clears a completed goal.
class _TodayHabitTile extends StatelessWidget {
  const _TodayHabitTile({
    required this.item,
    required this.interactive,
    required this.anchor,
    required this.onToggle,
    required this.onSelectDay,
    required this.onAddAmount,
    required this.onRemoveAmount,
    required this.onCompleteGoal,
    required this.onOpenEntry,
    this.onLongPress,
    this.clock,
    super.key,
  });

  final TodayHabit item;

  /// False while browsing another day: state is shown, never changed.
  final bool interactive;

  /// The day the screen is showing; the week strip follows it.
  final DateTime anchor;
  final VoidCallback onToggle;
  final ValueChanged<DateTime> onSelectDay;
  final VoidCallback onAddAmount;
  final VoidCallback onRemoveAmount;
  final VoidCallback onCompleteGoal;

  /// Opens the exact-amount entry sheet (long-press on the amount pill).
  final VoidCallback onOpenEntry;

  /// Long-press (mood on a checked day); null when not applicable.
  final VoidCallback? onLongPress;

  /// Test clock handed to the timer sheet; production passes null so the
  /// sheet reads the wall clock.
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final habit = item.habit;
    final color = Color(habit.color);
    final measurable = item.targetAmount != null;

    // The trailing control. While browsing another day there is nothing to
    // press: measurable habits show their progress text, classic habits a
    // static check/outline icon mirroring the pill's state.
    final Widget trailing;
    if (!interactive) {
      trailing = measurable
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                l10n.amountProgress(
                  formatAmount(item.amountToday ?? 0),
                  formatAmount(item.targetAmount ?? 1),
                ),
                style: theme.typography.baseline.labelMedium.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          : SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: Icon(
                  item.checkedToday
                      ? M3EIcons.check_circle
                      : M3EIcons.radio_button_unchecked,
                  size: 24,
                  // Theme roles rather than the raw habit color: a static
                  // glyph needs 3:1, which user-picked colors don't guarantee.
                  color: item.checkedToday
                      ? theme.colorScheme.primary
                      : theme.colorScheme.outline,
                  // "Not done yet" is the existing pending-state copy; the
                  // unchecked glyph should not be silent for screen readers.
                  semanticLabel: item.checkedToday
                      ? l10n.completedLabel
                      : l10n.a11yHeatmapPending,
                ),
              ),
            );
    } else if (measurable) {
      trailing = AmountPill(
        key: ValueKey('amount-pill-${habit.id}'),
        habitName: habit.name,
        done: item.amountToday ?? 0,
        target: item.targetAmount ?? 1,
        complete: item.checkedToday,
        color: color,
        onAdd: onAddAmount,
        onRemove: onRemoveAmount,
        onClear: onCompleteGoal,
        onOpenEntry: onOpenEntry,
      );
    } else {
      trailing = CheckPill(
        checked: item.checkedToday,
        activeColor: color,
        onChanged: (_) => onToggle(),
        semanticLabel: item.checkedToday
            ? l10n.undoCheckInHabit(habit.name)
            : l10n.checkInHabit(habit.name),
      );
    }

    return M3ECard(
      variant: M3ECardVariant.filled,
      // M3 filled cards keep surfaceContainerHighest; a low-alpha accent wash
      // adds identity without changing the foreground role.
      color: item.checkedToday
          ? null
          : AppSurfaces.tint(theme.colorScheme, color),
      border: item.checkedToday
          ? null
          : BorderSide(color: AppSurfaces.accentBorder(color)),
      // M3 card left/right padding is 16dp.
      padding: EdgeInsets.zero,
      // M3: a card holds actions or is an action, never both. The card-level
      // long press (mood/multi-select) spans the whole tile, week strip
      // included; taps stay with the controls inside.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          // With a timer affordance and the amount pill, a
                          // 320dp tile leaves the name area very little room.
                          // The streak badge is secondary: below this width
                          // the name keeps the space instead.
                          final showStreakBadge = constraints.maxWidth >= 120;
                          return Row(
                            children: [
                              SlowSpin(
                                active: item.checkedToday,
                                child: MorphingShape(
                                  from: M3EShapeKind.cookie6Sided,
                                  to: M3EShapeKind.cookie9Sided,
                                  active: item.checkedToday,
                                  size: 38,
                                  color: color.withValues(alpha: 0.18),
                                  activeColor: color.withValues(alpha: 0.28),
                                  childBuilder: (t) => Icon(
                                    habitIconForKey(habit.iconKey),
                                    size: 19 * (0.96 + 0.04 * t),
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      habit.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme
                                          .typography
                                          .baseline
                                          .titleMedium
                                          .copyWith(
                                            decoration: item.checkedToday
                                                ? TextDecoration.lineThrough
                                                : null,
                                            color: item.checkedToday
                                                ? theme
                                                      .colorScheme
                                                      .onSurfaceVariant
                                                : theme.colorScheme.onSurface,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              if (showStreakBadge) ...[
                                const SizedBox(width: 8),
                                _HabitStreakBadge(
                                  habitId: habit.id,
                                  active: item.checkedToday,
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                  if (interactive && HabitTimerButton.appliesTo(habit)) ...[
                    const SizedBox(width: 4),
                    HabitTimerButton(habit: habit, clock: clock),
                  ],
                  const SizedBox(width: 12),
                  trailing,
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: HabitWeekStrip(
                habit: habit,
                anchor: anchor,
                onToggleToday: interactive ? onToggle : null,
                onSelectDay: interactive ? onSelectDay : null,
                interactive: interactive,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HabitStreakBadge extends ConsumerWidget {
  const _HabitStreakBadge({required this.habitId, required this.active});

  final int habitId;

  /// Whether the habit is done today; the flame flickers only then.
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final streak = ref.watch(habitStreakProvider(habitId));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FlamePulse(
          active: active,
          child: Icon(
            M3EIcons.local_fire_department,
            size: 15,
            color: streak.currentStreak > 0
                ? theme.colorScheme.tertiary
                : theme.colorScheme.outline,
          ),
        ),
        const SizedBox(width: 2),
        RollingNumber(
          value: streak.currentStreak,
          style: theme.typography.emphasized.titleSmall,
          semanticsLabel: l10n.a11yStreak(streak.currentStreak),
        ),
      ],
    );
  }
}
