import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion/spring_switcher.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_surfaces.dart';
import '../../core/widgets/chip_hit_area.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/providers.dart';
import '../../data/repositories/undo_delete.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../l10n/generated/app_localizations.dart';
import '../selection/selection_action_bar.dart';
import '../shell/feature_placeholders.dart';
import '../today/widgets/floating_pills.dart';
import '../undo/undo_snackbar.dart';
import 'habit_editor_sheet.dart';
import 'habit_providers.dart';
import 'relapse_sheet.dart';
import 'widgets/habit_card.dart';

/// The Habits tab: active habits with check-pills, streaks, and tokens, plus
/// multi-select bulk check-in/delete.
class HabitsScreen extends ConsumerStatefulWidget {
  const HabitsScreen({super.key});

  @override
  ConsumerState<HabitsScreen> createState() => _HabitsScreenState();
}

class _HabitsScreenState extends ConsumerState<HabitsScreen> {
  final Set<int> _selected = <int>{};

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
    final wide = MediaQuery.sizeOf(context).width >= 840;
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
            ? M3EIconButton(
                variant: M3EIconButtonVariant.standard,
                icon: const Icon(M3EIcons.close),
                tooltip: l10n.clearSelection,
                onPressed: _clearSelection,
              )
            : null,
        actions: _selecting
            ? [
                M3EIconButton(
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
            : const [ArchivedHabitsAction(), SearchAction(), SettingsAction()],
      ),
      floatingActionButton: _selecting
          ? null
          : wide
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
      body: habits.isEmpty
          ? const _EmptyState()
          : Column(
              children: [
                if (routines.isNotEmpty)
                  SizedBox(
                    // Chip labels grow with the system text scale.
                    height: 56 * MediaQuery.textScalerOf(context).scale(1.0),
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        _chip(
                          l10n.all,
                          filter == null,
                          () => ref
                              .read(routineFilterProvider.notifier)
                              .set(null),
                        ),
                        for (final routine in routines)
                          _chip(
                            routine.name,
                            filter == routine.id,
                            () => ref
                                .read(routineFilterProvider.notifier)
                                .set(filter == routine.id ? null : routine.id),
                          ),
                        _chip(
                          l10n.unrouted,
                          filter == -1,
                          () => ref
                              .read(routineFilterProvider.notifier)
                              .set(filter == -1 ? null : -1),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: SpringSwitcher(
                    switchKey: ValueKey('routine-$filter'),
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
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                            children: [
                              if (routines.isEmpty)
                                ..._cards(context, ref, visible),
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
                                    children: _cards(
                                      context,
                                      ref,
                                      visible
                                          .where(
                                            (h) => h.routineId == routine.id,
                                          )
                                          .toList(),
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
                                    children: _cards(
                                      context,
                                      ref,
                                      visible
                                          .where((h) => h.routineId == null)
                                          .toList(),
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

  List<Widget> _cards(BuildContext context, WidgetRef ref, List<Habit> habits) {
    return [
      for (final habit in habits)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: HabitCard(
            key: ValueKey('habit-${habit.id}'),
            habit: habit,
            selected: _selected.contains(habit.id),
            onLongPress: () => _toggleSelection(habit.id),
            onTap: _selecting
                ? () => _toggleSelection(habit.id)
                : () => context.pushNamed(
                    AppRouteNames.habitDetail,
                    pathParameters: {'id': '${habit.id}'},
                  ),
            onCheckIn: _selecting
                ? () => _toggleSelection(habit.id)
                : () => _toggleToday(ref, habit.id),
            onLogRelapse: () => _logRelapse(context, ref, habit.id),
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
    return FloatingPills(
      icon: M3EIcons.repeat,
      message: AppLocalizations.of(context).habitsEmpty,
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
