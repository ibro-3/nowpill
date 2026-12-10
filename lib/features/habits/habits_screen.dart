import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/layout/two_pane.dart';
import '../../core/layout/window_size_builder.dart';
import '../../core/motion/spring_entrance.dart';
import '../../core/motion/spring_press.dart';
import '../../core/motion/spring_switcher.dart';
import '../../core/router/app_router.dart';
import '../../core/router/route_query.dart';
import '../../core/theme/app_surfaces.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/chip_hit_area.dart';
import '../../core/widgets/connected_choice_group.dart';
import '../../core/widgets/focusable_card.dart';
import '../../core/widgets/soul_illustration.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/providers.dart';
import '../../data/repositories/undo_delete.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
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
  const HabitsScreen({this.initialRoutineId, this.initialDetailId, super.key});

  /// Routine filter mirrored from `?routine=` in the route query.
  final int? initialRoutineId;

  /// Selected habit mirrored from `?habit=` for the wide-screen detail pane.
  final int? initialDetailId;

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
  }

  @override
  void didUpdateWidget(covariant HabitsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialDetailId != widget.initialDetailId) {
      _selectedDetailId = widget.initialDetailId;
    }
    _applyQuery(oldWidget);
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
        in ref.watch(activeHabitsProvider).value ?? const <Habit>[]) {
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

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final habits = ref.watch(activeHabitsProvider).value ?? const [];
    final routines = ref.watch(allRoutinesProvider).value ?? const <Routine>[];
    final filter = ref.watch(routineFilterProvider);
    final viewMode = ref.watch(habitsViewModeProvider);
    // Bulk selection needs the list cards' long-press affordances, so it
    // always renders in list mode even when Grid is selected.
    final grid = viewMode == HabitsViewMode.grid && !_selecting;
    final visible = habits.where((habit) {
      if (filter == null) return true;
      if (filter == -1) return habit.routineId == null;
      return habit.routineId == filter;
    }).toList();

    return Scaffold(
      // The shell paints the shared ambient backdrop behind the branch.
      backgroundColor: Colors.transparent,
      appBar: M3EAppBar.top(
        // Keep the ambient backdrop continuous behind the bar.
        backgroundColor: Colors.transparent,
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
            : const [
                TemplatesAction(),
                ArchivedHabitsAction(),
                SearchAction(),
                SettingsAction(),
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
                            _chip(
                              l10n.unrouted,
                              filter == -1,
                              () => _setRoutine(filter == -1 ? null : -1),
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
                                      (filter == null || filter == -1))
                                    if (visible.any((h) => h.routineId == null))
                                      _RoutineSection(
                                        key: const ValueKey(
                                          'routine-section-unrouted',
                                        ),
                                        name: l10n.unrouted,
                                        color: theme.colorScheme.outline,
                                        theme: theme,
                                        children: _rows(
                                          context,
                                          ref,
                                          visible
                                              .where((h) => h.routineId == null)
                                              .toList(),
                                          grid,
                                        ),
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
      for (var i = 0; i < habits.length; i++)
        SpringEntrance(
          // Keyed by habit id so a data rebuild (check-in, reorder) keeps the
          // entrance state instead of replaying the pop; only newly mounted
          // rows animate. Index stagger is capped inside SpringEntrance.
          key: ValueKey('habit-entrance-${habits[i].id}'),
          index: i,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppFocusableCard(
              onActivate: _selecting
                  ? () => _toggleSelection(habits[i].id)
                  : () => _openDetail(habits[i].id),
              child: HabitCard(
                key: ValueKey('habit-${habits[i].id}'),
                habit: habits[i],
                selected: _selected.contains(habits[i].id),
                onLongPress: () => _toggleSelection(habits[i].id),
                onTap: _selecting
                    ? () => _toggleSelection(habits[i].id)
                    : () => _openDetail(habits[i].id),
                onCheckIn: _selecting
                    ? () => _toggleSelection(habits[i].id)
                    : () => _toggleToday(ref, habits[i].id),
                onLogRelapse: () => _logRelapse(context, ref, habits[i].id),
              ),
            ),
          ),
        ),
    ];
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
