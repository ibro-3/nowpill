import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/layout/two_pane.dart';
import '../../core/layout/window_size_builder.dart';
import '../../core/motion/spring_entrance.dart';
import '../../core/motion/spring_press.dart';
import '../../core/motion/spring_switcher.dart';
import '../../core/platform/logged_async_value.dart';
import '../../core/router/app_router.dart';
import '../../core/router/route_query.dart';
import '../../core/settings/app_settings_provider.dart';
import '../../core/theme/app_surfaces.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/app_overflow_menu.dart';
import '../../core/widgets/chip_hit_area.dart';
import '../../core/widgets/connected_choice_group.dart';
import '../../core/widgets/focusable_card.dart';
import '../../core/widgets/soul_illustration.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/providers.dart';
import '../../data/repositories/undo_delete.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../domain/habit_ordering.dart';
import '../../l10n/generated/app_localizations.dart';
import '../selection/selection_action_bar.dart';
import '../shell/feature_placeholders.dart';
import '../undo/undo_snackbar.dart';
import 'habit_detail_screen.dart';
import 'habit_editor_sheet.dart';
import 'habit_providers.dart';
import 'relapse_sheet.dart';
import 'widgets/habit_card.dart';
import 'widgets/habit_grid_row.dart';

/// The Habits tab: active habits with check-pills, streaks, and tokens, plus
/// multi-select bulk check-in/delete.
class HabitsScreen extends ConsumerStatefulWidget {
  const HabitsScreen({
    this.initialRoutineId,
    this.initialDetailId,
    this.initialNewHabit = false,
    super.key,
  });

  /// Routine filter mirrored from `?routine=` in the route query.
  final int? initialRoutineId;

  /// Selected habit mirrored from `?habit=` for the wide-screen detail pane.
  final int? initialDetailId;

  /// Set by `?new=1` (launcher shortcut / deep link): open the editor once.
  final bool initialNewHabit;

  @override
  ConsumerState<HabitsScreen> createState() => _HabitsScreenState();
}

class _HabitsScreenState extends ConsumerState<HabitsScreen> {
  final Set<int> _selected = <int>{};

  int? _selectedDetailId;

  /// Set during build so card taps know whether a detail pane is visible.
  bool _useTwoPane = false;

  @override
  void initState() {
    super.initState();
    _selectedDetailId = widget.initialDetailId;
    _applyQuery(null);
    _openNewHabitOnce(null);
  }

  @override
  void didUpdateWidget(covariant HabitsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialDetailId != widget.initialDetailId) {
      _selectedDetailId = widget.initialDetailId;
    }
    _applyQuery(oldWidget);
    _openNewHabitOnce(oldWidget);
  }

  /// Opens the editor for `?new=1` exactly once, then clears the query so a
  /// back navigation does not reopen it.
  void _openNewHabitOnce(HabitsScreen? old) {
    final shouldOpen =
        widget.initialNewHabit && (old == null || !old.initialNewHabit);
    if (!shouldOpen) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showHabitEditor(context);
      RouteQuery.replace(context, updates: {'new': null});
    });
  }

  /// Defer the provider write: Riverpod disallows writes during lifecycle
  /// callbacks.
  void _applyQuery(HabitsScreen? old) {
    final changed = old == null
        ? widget.initialRoutineId != null
        : old.initialRoutineId != widget.initialRoutineId;
    if (!changed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(routineFilterProvider.notifier).set(widget.initialRoutineId);
    });
  }

  void _setRoutine(int? id) {
    ref.read(routineFilterProvider.notifier).set(id);
    RouteQuery.replace(context, updates: {'routine': id?.toString()});
  }

  void _openDetail(int id) {
    if (_useTwoPane) {
      setState(() => _selectedDetailId = id);
      RouteQuery.replace(context, updates: {'habit': id.toString()});
    } else {
      context.pushNamed(
        AppRouteNames.habitDetail,
        pathParameters: {'id': '$id'},
      );
    }
  }

  bool get _selecting => _selected.isNotEmpty;

  void _toggleSelection(int id) {
    setState(() {
      if (!_selected.remove(id)) _selected.add(id);
    });
  }

  void _clearSelection() => setState(_selected.clear);

  Future<void> _bulkCheckIn() async {
    final repo = ref.read(habitRepositoryProvider);
    final today = formatDate(DateTime.now());
    for (final habit
        in ref.watch(activeHabitsProvider).loggedValue ?? const <Habit>[]) {
      if (!_selected.contains(habit.id)) continue;
      if (habit.kind == HabitKind.quit) continue;
      await repo.checkIn(habit.id, today, amount: habit.targetAmount);
    }
    _clearSelection();
  }

  Future<void> _bulkDelete() async {
    final repo = ref.read(habitRepositoryProvider);
    final snapshots = <UndoSnapshot>[];
    for (final id in _selected.toList()) {
      final snapshot = await repo.deleteWithUndo(id);
      if (snapshot != null) snapshots.add(snapshot);
    }
    _clearSelection();
    if (mounted) showBulkDeleteUndo(context, ref, snapshots);
  }

  Future<void> _bulkArchive() async {
    final repo = ref.read(habitRepositoryProvider);
    final l10n = AppLocalizations.of(context);
    final count = _selected.length;
    for (final id in _selected.toList()) {
      await repo.archive(id);
    }
    _clearSelection();
    if (mounted) M3ESnackbar.show(context, message: l10n.bulkArchived(count));
  }

  Future<void> _bulkMove() async {
    final l10n = AppLocalizations.of(context);
    final routines =
        ref.read(allRoutinesProvider).loggedValue ?? const <Routine>[];
    if (routines.isEmpty) {
      M3ESnackbar.show(context, message: l10n.bulkNoRoutines);
      return;
    }
    final picked = await M3EDialog.show<int>(
      context,
      dialog: M3EDialog(
        title: l10n.bulkMovePickRoutine,
        content: SingleChildScrollView(
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final routine in routines)
                  ListTile(
                    key: ValueKey('bulk-routine-${routine.id}'),
                    leading: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: Color(routine.color),
                        shape: BoxShape.circle,
                      ),
                    ),
                    title: Text(routine.name),
                    onTap: () => Navigator.of(context).pop(routine.id),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          M3EButton(
            style: M3EButtonStyle.text,
            onPressed: () => Navigator.of(context).pop(),
            label: Text(l10n.cancel),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    final repo = ref.read(habitRepositoryProvider);
    final count = _selected.length;
    for (final id in _selected.toList()) {
      await repo.setHabitRoutine(id, picked);
    }
    _clearSelection();
    if (mounted) M3ESnackbar.show(context, message: l10n.bulkMoved(count));
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final habits = ref.watch(activeHabitsProvider).loggedValue ?? const [];
    final routines =
        ref.watch(allRoutinesProvider).loggedValue ?? const <Routine>[];
    final filter = ref.watch(routineFilterProvider);
    final viewMode = ref.watch(habitsViewModeProvider);
    // Bulk selection needs the list cards' long-press affordances, so it
    // always renders in list mode even when Grid is selected.
    final grid = viewMode == HabitsViewMode.grid && !_selecting;
    final sort = ref.watch(currentSettingsProvider).habitSort;
    final visible = habits.where((habit) {
      if (filter == null) return true;
      return habit.routineId == filter;
    }).toList();
    if (sort != HabitSort.manual) {
      final streaks = sort == HabitSort.streak
          ? {
              for (final habit in visible)
                habit.id: ref
                    .watch(habitStreakProvider(habit.id))
                    .currentStreak,
            }
          : const <int, int>{};
      visible.sort(
        (a, b) => compareHabitOrder(
          sort: sort,
          aSortOrder: a.sortOrder,
          bSortOrder: b.sortOrder,
          aName: a.name,
          bName: b.name,
          aReminderMinutes: _reminderMinutes(a),
          bReminderMinutes: _reminderMinutes(b),
          aStreak: streaks[a.id] ?? 0,
          bStreak: streaks[b.id] ?? 0,
        ),
      );
    }
    // Drag-to-reorder needs one flat list: with routine sections the drop
    // target would be ambiguous, so the grouped feed keeps its sections.
    final canReorder =
        !grid && !_selecting && routines.isEmpty && visible.length > 1;

    return Scaffold(
      // The shell paints the shared ambient backdrop behind the branch.
      backgroundColor: Colors.transparent,
      appBar: M3EAppBar.top(
        titleText: _selecting
            ? l10n.bulkSelected(_selected.length)
            : l10n.navHabits,
        leading: _selecting
            ? AppIconButton(
                variant: M3EIconButtonVariant.standard,
                icon: const Icon(M3EIcons.close),
                tooltip: l10n.clearSelection,
                onPressed: _clearSelection,
              )
            : null,
        actions: _selecting
            ? [
                AppIconButton(
                  variant: M3EIconButtonVariant.standard,
                  icon: const Icon(M3EIcons.select_all),
                  tooltip: l10n.selectAll,
                  onPressed: () => setState(
                    () => _selected
                      ..clear()
                      ..addAll(habits.map((h) => h.id)),
                  ),
                ),
              ]
            : [
                _SortMenu(
                  current: sort,
                  iconFor: _sortIcon,
                  labelFor: _sortLabel,
                  onPicked: (picked) => ref
                      .read(appSettingsProvider.notifier)
                      .setHabitSort(picked),
                ),
                const SearchAction(),
                // One or two essential actions stay in the bar; the rest
                // live in the overflow (M3 app-bar rule).
                AppBarOverflowMenu(
                  items: [
                    AppOverflowItem(
                      icon: M3EIcons.calendar_month_outlined,
                      label: l10n.navPlanner,
                      onPressed: () => openPlanner(context),
                    ),
                    AppOverflowItem(
                      icon: M3EIcons.library_add,
                      label: l10n.templatesTitle,
                      onPressed: () => openTemplates(context),
                    ),
                    AppOverflowItem(
                      icon: M3EIcons.archive,
                      label: l10n.archivedHabits,
                      onPressed: () => openArchivedHabits(context),
                    ),
                    AppOverflowItem(
                      icon: M3EIcons.settings_outlined,
                      label: l10n.settings,
                      onPressed: () => openSettings(context),
                    ),
                  ],
                ),
              ],
      ),
      floatingActionButton: AppWindowBuilder(
        builder: (context, constraints, size) {
          if (_selecting) return const SizedBox.shrink();
          // Prominent creation action: deeper squish than list controls.
          return SpringPress(
            pressedScale: 0.90,
            child: size.isWide
                ? M3EExtendedFab(
                    label: l10n.newHabit,
                    icon: const Icon(M3EIcons.add),
                    size: M3EExtendedFabSize.medium,
                    onPressed: () => showHabitEditor(context),
                  )
                : M3EFab(
                    icon: const Icon(M3EIcons.add),
                    tooltip: l10n.newHabit,
                    onPressed: () => showHabitEditor(context),
                  ),
          );
        },
      ),
      body: AppWindowBuilder(
        builder: (context, constraints, size) {
          _useTwoPane = size.isWide;
          final feed = habits.isEmpty
              ? const _EmptyState()
              : Column(
                  children: [
                    if (!_selecting)
                      Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          16,
                          12,
                          16,
                          4,
                        ),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: ConnectedChoiceGroup<HabitsViewMode>(
                            values: const [
                              HabitsViewMode.list,
                              HabitsViewMode.grid,
                            ],
                            labels: [l10n.habitsViewList, l10n.habitsViewGrid],
                            selected: viewMode,
                            semanticLabel: l10n.navHabits,
                            onChanged: (mode) => ref
                                .read(habitsViewModeProvider.notifier)
                                .set(mode),
                          ),
                        ),
                      ),
                    if (routines.isNotEmpty)
                      SizedBox(
                        // Chip labels grow with the system text scale.
                        height:
                            56 * MediaQuery.textScalerOf(context).scale(1.0),
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          children: [
                            _chip(
                              l10n.all,
                              filter == null,
                              () => _setRoutine(null),
                            ),
                            for (final routine in routines)
                              _chip(
                                routine.name,
                                filter == routine.id,
                                () => _setRoutine(
                                  filter == routine.id ? null : routine.id,
                                ),
                              ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: SpringSwitcher(
                        switchKey: ValueKey(
                          'routine-$filter-${grid ? 'grid' : 'list'}',
                        ),
                        child: visible.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(32),
                                  child: Text(
                                    l10n.habitsEmptyActive,
                                    style: theme.typography.baseline.bodyMedium,
                                  ),
                                ),
                              )
                            : canReorder
                            ? ReorderableListView.builder(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  12,
                                  16,
                                  96,
                                ),
                                buildDefaultDragHandles: false,
                                itemCount: visible.length,
                                onReorderItem: (oldIndex, newIndex) =>
                                    _reorder(ref, visible, oldIndex, newIndex),
                                itemBuilder: (context, i) =>
                                    _reorderableRow(context, ref, visible, i),
                              )
                            : ListView(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  12,
                                  16,
                                  96,
                                ),
                                children: [
                                  if (routines.isEmpty)
                                    ..._rows(context, ref, visible, grid),
                                  for (final routine in routines)
                                    if (filter == null ||
                                        filter == routine.id &&
                                            visible.any(
                                              (h) => h.routineId == routine.id,
                                            ))
                                      _RoutineSection(
                                        key: ValueKey(
                                          'routine-section-${routine.id}',
                                        ),
                                        name: routine.name,
                                        color: Color(routine.color),
                                        theme: theme,
                                        children: _rows(
                                          context,
                                          ref,
                                          visible
                                              .where(
                                                (h) =>
                                                    h.routineId == routine.id,
                                              )
                                              .toList(),
                                          grid,
                                        ),
                                      ),
                                  if (routines.isNotEmpty &&
                                      filter == null &&
                                      visible.any((h) => h.routineId == null))
                                    ..._rows(
                                      context,
                                      ref,
                                      visible
                                          .where((h) => h.routineId == null)
                                          .toList(),
                                      grid,
                                    ),
                                ],
                              ),
                      ),
                    ),
                    if (_selecting)
                      SelectionActionBar(
                        count: _selected.length,
                        primaryLabel: l10n.bulkCheckIn,
                        icon: M3EIcons.check,
                        onPrimary: _bulkCheckIn,
                        onDelete: _bulkDelete,
                        onArchive: _bulkArchive,
                        onMove: _bulkMove,
                        onClear: _clearSelection,
                      ),
                  ],
                );
          if (!size.isWide) return feed;

          final selected = _selectedDetailId;
          final hasSelected =
              selected != null && habits.any((h) => h.id == selected);
          return AppTwoPane(
            resizable: true,
            resizeLabel: l10n.a11yResizePanes,
            list: feed,
            detail: hasSelected
                ? HabitDetailScreen(habitId: selected, embedded: true)
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            M3EIcons.repeat,
                            size: 40,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            l10n.detailEmptyTitle,
                            style: theme.typography.emphasized.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            l10n.detailEmptyBody,
                            textAlign: TextAlign.center,
                            style: theme.typography.baseline.bodyMedium
                                .copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
          );
        },
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onPressed) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChipHitArea(
        onTap: onPressed,
        child: M3EChip(
          label: label,
          type: M3EChipType.filter,
          selected: selected,
          onPressed: onPressed,
        ),
      ),
    );
  }

  /// Habit reminder as minutes since local midnight (null when unset).
  int? _reminderMinutes(Habit habit) {
    final reminder = habit.reminderTime;
    if (reminder == null) return null;
    final local = reminder.toLocal();
    return local.hour * 60 + local.minute;
  }

  String _sortLabel(AppLocalizations l10n, HabitSort sort) => switch (sort) {
    HabitSort.manual => l10n.sortManual,
    HabitSort.nextDue => l10n.sortNextDue,
    HabitSort.streak => l10n.sortStreak,
    HabitSort.name => l10n.sortName,
  };

  IconData _sortIcon(HabitSort sort) => switch (sort) {
    HabitSort.manual => M3EIcons.reorder,
    HabitSort.nextDue => M3EIcons.schedule,
    HabitSort.streak => M3EIcons.local_fire_department,
    HabitSort.name => M3EIcons.sort_by_alpha,
  };

  /// Rows for the current view mode; Grid rows are tap-to-detail only
  /// (no bulk selection — selecting forces list mode above).
  List<Widget> _rows(
    BuildContext context,
    WidgetRef ref,
    List<Habit> habits,
    bool grid,
  ) {
    if (!grid) return _cards(context, ref, habits);
    return [
      for (var i = 0; i < habits.length; i++)
        SpringEntrance(
          key: ValueKey('habit-grid-entrance-${habits[i].id}'),
          index: i,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: HabitGridRow(
              key: ValueKey('habit-grid-${habits[i].id}'),
              habit: habits[i],
              onTap: () => _openDetail(habits[i].id),
            ),
          ),
        ),
    ];
  }

  List<Widget> _cards(BuildContext context, WidgetRef ref, List<Habit> habits) {
    return [
      for (var i = 0; i < habits.length; i++) _card(context, ref, habits[i], i),
    ];
  }

  Widget _card(BuildContext context, WidgetRef ref, Habit habit, int index) {
    return SpringEntrance(
      // Keyed by habit id so a data rebuild (check-in, reorder) keeps the
      // entrance state instead of replaying the pop; only newly mounted
      // rows animate. Index stagger is capped inside SpringEntrance.
      key: ValueKey('habit-entrance-${habit.id}'),
      index: index,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: AppFocusableCard(
          onActivate: _selecting
              ? () => _toggleSelection(habit.id)
              : () => _openDetail(habit.id),
          child: HabitCard(
            key: ValueKey('habit-${habit.id}'),
            habit: habit,
            selected: _selected.contains(habit.id),
            onLongPress: () => _toggleSelection(habit.id),
            onTap: _selecting
                ? () => _toggleSelection(habit.id)
                : () => _openDetail(habit.id),
            onCheckIn: _selecting
                ? () => _toggleSelection(habit.id)
                : () => _toggleToday(ref, habit.id),
            onSelectDay: _selecting
                ? null
                : (day) => _backfillDay(ref, habit.id, day),
            onLogRelapse: () => _logRelapse(context, ref, habit.id),
          ),
        ),
      ),
    );
  }

  /// One draggable row: a 48dp handle plus the normal habit card.
  Widget _reorderableRow(
    BuildContext context,
    WidgetRef ref,
    List<Habit> habits,
    int index,
  ) {
    final habit = habits[index];
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    return KeyedSubtree(
      key: ValueKey('habit-reorder-${habit.id}'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ReorderableDragStartListener(
            index: index,
            child: Semantics(
              label: l10n.reorderHabits,
              child: SizedBox(
                width: 48,
                height: 48,
                child: Icon(
                  M3EIcons.drag_indicator,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          Expanded(child: _card(context, ref, habit, index)),
        ],
      ),
    );
  }

  Future<void> _reorder(
    WidgetRef ref,
    List<Habit> visible,
    int oldIndex,
    int newIndex,
  ) async {
    final ids = visible.map((h) => h.id).toList();
    final moved = ids.removeAt(oldIndex);
    ids.insert(newIndex, moved);
    await ref.read(habitRepositoryProvider).reorder(ids);
    // A drag is an explicit manual choice: leave any derived sort behind.
    ref.read(appSettingsProvider.notifier).setHabitSort(HabitSort.manual);
  }

  Future<void> _logRelapse(
    BuildContext context,
    WidgetRef ref,
    int habitId,
  ) async {
    final note = await showRelapseDialog(context);
    if (note == null) return;
    await ref
        .read(habitRepositoryProvider)
        .logRelapse(
          habitId,
          formatDate(DateTime.now()),
          note: note.isEmpty ? null : note,
        );
    if (context.mounted) {
      M3ESnackbar.show(
        context,
        message: AppLocalizations.of(context).relapseLogged,
      );
    }
  }

  Future<void> _toggleToday(WidgetRef ref, int habitId) async {
    final repo = ref.read(habitRepositoryProvider);
    final today = formatDate(DateTime.now());
    final checked = ref.read(habitCheckedTodayProvider(habitId));
    if (checked) {
      await repo.removeCheckIn(habitId, today);
    } else {
      // Measurable habits: the list pill completes the whole goal (partial
      // progress is logged from the Today stepper).
      final target = ref.read(habitProvider(habitId)).value?.targetAmount;
      await repo.checkIn(habitId, today, amount: target);
    }
  }

  /// Week-strip tap on a past day: toggles a full check-in, like the heatmap's
  /// auto mode. The freeze/skip choice stays in the habit detail screen.
  Future<void> _backfillDay(WidgetRef ref, int habitId, DateTime day) async {
    final repo = ref.read(habitRepositoryProvider);
    final key = formatDate(day);
    final checkins =
        ref.read(checkinsByHabitProvider)[habitId] ?? const <HabitCheckin>[];
    if (checkins.any((c) => c.date == key)) {
      await repo.removeCheckIn(habitId, key);
      return;
    }
    final target = ref.read(habitsByIdProvider)[habitId]?.targetAmount;
    await repo.checkIn(habitId, key, amount: target);
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    return Center(
      // At 2x text on a small phone the column outgrows the screen; let it
      // scroll instead of overflowing.
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SoulIllustration(shape: M3EShapeKind.cookie6Sided, size: 96),
            const SizedBox(height: 20),
            Text(
              l10n.emptyHabitsTitle,
              textAlign: TextAlign.center,
              style: theme.typography.emphasized.titleMedium.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              l10n.emptyHabitsBody,
              textAlign: TextAlign.center,
              style: theme.typography.baseline.bodyLarge.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoutineSection extends StatelessWidget {
  const _RoutineSection({
    required this.name,
    required this.color,
    required this.theme,
    required this.children,
    super.key,
  });

  final String name;
  final Color color;
  final M3EThemeData theme;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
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
              Expanded(
                child: Text(
                  name,
                  style: theme.typography.emphasized.titleSmall.copyWith(
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
              Text(
                '${children.length}',
                style: theme.typography.baseline.labelSmall.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }
}

/// App-bar sort picker. An anchored menu (M3's compact-choice pattern) keeps
/// all four options on screen at every window size, unlike a half sheet.
class _SortMenu extends StatelessWidget {
  const _SortMenu({
    required this.current,
    required this.iconFor,
    required this.labelFor,
    required this.onPicked,
  });

  final HabitSort current;
  final IconData Function(HabitSort) iconFor;
  final String Function(AppLocalizations, HabitSort) labelFor;
  final ValueChanged<HabitSort> onPicked;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return MenuAnchor(
      builder: (context, controller, child) => AppIconButton(
        key: const ValueKey('habit-sort-action'),
        variant: M3EIconButtonVariant.standard,
        icon: const Icon(M3EIcons.sort),
        tooltip: l10n.sortHabits,
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
      menuChildren: [
        for (final sort in HabitSort.values)
          MenuItemButton(
            key: ValueKey('habit-sort-${sort.name}'),
            leadingIcon: Icon(iconFor(sort)),
            trailingIcon: sort == current ? const Icon(M3EIcons.check) : null,
            onPressed: () => onPicked(sort),
            child: Text(labelFor(l10n, sort)),
          ),
      ],
    );
  }
}
