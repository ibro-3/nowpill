import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/layout/responsive_list.dart';
import '../../core/layout/window_size_builder.dart';
import '../../core/motion/spring_switcher.dart';
import '../../core/router/route_query.dart';
import '../../core/widgets/focusable_card.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/providers.dart';
import '../../data/repositories/undo_delete.dart';
import '../../l10n/generated/app_localizations.dart';
import '../selection/selection_action_bar.dart';
import '../shell/feature_placeholders.dart';
import '../today/widgets/floating_pills.dart';
import '../undo/undo_snackbar.dart';
import 'task_editor_sheet.dart';
import 'task_filter.dart';
import 'task_providers.dart';
import 'widgets/task_card.dart';

/// The Tasks tab: filterable list of to-dos with a create FAB and multi-select
/// actions for bulk complete/delete.
class TasksScreen extends ConsumerStatefulWidget {
  const TasksScreen({
    this.initialFilter,
    this.initialTagId,
    this.initialListId,
    super.key,
  });

  /// Filters mirrored from the route query (`?view=&tag=&list=`).
  final TaskFilter? initialFilter;
  final int? initialTagId;
  final int? initialListId;

  @override
  ConsumerState<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends ConsumerState<TasksScreen> {
  final Set<int> _selected = <int>{};

  @override
  void initState() {
    super.initState();
    // Cold deep links and reloads start from the URL; plain tab visits keep
    // the last-used filters so switching tabs never resets the list.
    _applyQuery(null);
  }

  @override
  void didUpdateWidget(covariant TasksScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _applyQuery(oldWidget);
  }

  /// Riverpod forbids provider writes during build/lifecycle callbacks, so
  /// route-driven filter changes are applied on the next frame.
  void _applyQuery(TasksScreen? old) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final filterChanged = old == null
          ? widget.initialFilter != null
          : old.initialFilter != widget.initialFilter;
      if (filterChanged) {
        ref
            .read(taskFilterProvider.notifier)
            .set(widget.initialFilter ?? TaskFilter.today);
      }
      final tagChanged = old == null
          ? widget.initialTagId != null
          : old.initialTagId != widget.initialTagId;
      if (tagChanged) {
        ref.read(taskTagFilterProvider.notifier).set(widget.initialTagId);
      }
      final listChanged = old == null
          ? widget.initialListId != null
          : old.initialListId != widget.initialListId;
      if (listChanged) {
        ref.read(taskListFilterProvider.notifier).set(widget.initialListId);
      }
    });
  }

  /// Writes the current filters back to the URL without adding history.
  void _syncUrl() {
    final filter = ref.read(taskFilterProvider);
    RouteQuery.replace(
      context,
      updates: {
        'view': filter == TaskFilter.today ? null : filter.name,
        'tag': ref.read(taskTagFilterProvider)?.toString(),
        'list': ref.read(taskListFilterProvider)?.toString(),
      },
    );
  }

  Widget _taskItem(BuildContext context, int i) {
    final task = ref.read(filteredTasksProvider)[i];
    return AppFocusableCard(
      onActivate: _selecting
          ? () => _toggleSelection(task.id)
          : () => showTaskEditor(context, task: task),
      child: TaskCard(
        task: task,
        selected: _selected.contains(task.id),
        onLongPress: () => _toggleSelection(task.id),
        onTap: _selecting
            ? () => _toggleSelection(task.id)
            : () => showTaskEditor(context, task: task),
        onToggleComplete: _selecting
            ? () => _toggleSelection(task.id)
            : () => _toggle(ref, task),
      ),
    );
  }

  /// `onReorderItem` supplies the final index (no down-move adjustment).
  Future<void> _reorderTasks(int oldIndex, int newIndex) async {
    final ids = ref.read(filteredTasksProvider).map((t) => t.id).toList();
    if (oldIndex < 0 || oldIndex >= ids.length) return;
    if (newIndex < 0 || newIndex >= ids.length) return;
    final moved = ids.removeAt(oldIndex);
    ids.insert(newIndex, moved);
    await ref.read(taskRepositoryProvider).reorder(ids);
  }

  bool get _selecting => _selected.isNotEmpty;

  void _toggleSelection(int id) {
    setState(() {
      if (!_selected.remove(id)) _selected.add(id);
    });
  }

  void _clearSelection() => setState(_selected.clear);

  Future<void> _bulkComplete() async {
    final repo = ref.read(taskRepositoryProvider);
    for (final task in ref.read(filteredTasksProvider)) {
      if (_selected.contains(task.id) && task.completedAt == null) {
        await repo.complete(task.id);
      }
    }
    _clearSelection();
  }

  Future<void> _bulkDelete() async {
    final repo = ref.read(taskRepositoryProvider);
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
    final l10n = AppLocalizations.of(context);
    final filter = ref.watch(taskFilterProvider);
    final tasks = ref.watch(filteredTasksProvider);
    final tags = ref.watch(allTagsProvider).value ?? const [];
    final tagFilter = ref.watch(taskTagFilterProvider);
    final lists = ref.watch(allTaskListsProvider).value ?? const [];
    final listFilter = ref.watch(taskListFilterProvider);
    // Filter chips grow with large system text; give their horizontal strips
    // room instead of clipping them to the default 44px.
    final chipRowHeight = 44 * MediaQuery.textScalerOf(context).scale(1.0);

    return Scaffold(
      // The shell paints the shared ambient backdrop behind the branch.
      backgroundColor: Colors.transparent,
      appBar: M3EAppBar.top(
        // Keep the ambient backdrop continuous behind the bar.
        backgroundColor: Colors.transparent,
        titleText: _selecting
            ? l10n.bulkSelected(_selected.length)
            : l10n.navTasks,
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
                      ..addAll(tasks.map((t) => t.id)),
                  ),
                ),
              ]
            : const [SearchAction(), SettingsAction()],
      ),
      floatingActionButton: AppWindowBuilder(
        builder: (context, constraints, size) {
          if (_selecting) return const SizedBox.shrink();
          return size.isWide
              ? M3EExtendedFab(
                  label: l10n.newTask,
                  icon: const Icon(M3EIcons.add),
                  size: M3EExtendedFabSize.medium,
                  onPressed: () => showTaskEditor(context),
                )
              : M3EFab(
                  icon: const Icon(M3EIcons.add),
                  tooltip: l10n.newTask,
                  onPressed: () => showTaskEditor(context),
                );
        },
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: M3EButtonGroup(
                selectedIndex: filter.index,
                onSelectedIndexChanged: (i) {
                  if (i != null) {
                    ref
                        .read(taskFilterProvider.notifier)
                        .set(TaskFilter.values[i]);
                    _syncUrl();
                  }
                },
                style: M3EButtonStyle.tonal,
                actions: [
                  M3EButtonGroupAction(label: Text(l10n.navToday)),
                  M3EButtonGroupAction(label: Text(l10n.upcoming)),
                  M3EButtonGroupAction(label: Text(l10n.all)),
                  M3EButtonGroupAction(label: Text(l10n.done)),
                ],
              ),
            ),
          ),
          SizedBox(
            height: chipRowHeight,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: Center(
                    child: M3EChip(
                      label: l10n.taskLists,
                      type: M3EChipType.filter,
                      selected: listFilter == null,
                      onPressed: () {
                        ref.read(taskListFilterProvider.notifier).set(null);
                        _syncUrl();
                      },
                    ),
                  ),
                ),
                for (final list in lists)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: Center(
                      child: M3EChip(
                        label: list.name,
                        type: M3EChipType.filter,
                        selected: listFilter == list.id,
                        onPressed: () {
                          ref
                              .read(taskListFilterProvider.notifier)
                              .set(listFilter == list.id ? null : list.id);
                          _syncUrl();
                        },
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: Center(
                    child: M3EChip(
                      label: l10n.newList,
                      type: M3EChipType.assist,
                      leading: const Icon(M3EIcons.add, size: 18),
                      onPressed: () => _createList(context, ref),
                    ),
                  ),
                ),
                Center(
                  child: M3EIconButton(
                    variant: M3EIconButtonVariant.standard,
                    icon: const Icon(M3EIcons.edit_outlined),
                    tooltip: l10n.manageLists,
                    onPressed: () => M3EBottomSheet.showAdaptive<void>(
                      context,
                      title: l10n.manageLists,
                      builder: (context) => const _ListManagerSheet(),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (tags.isNotEmpty)
            SizedBox(
              // Match the list-filter strip: large accessibility text must
              // not be clipped by a fixed-height chip row.
              height: chipRowHeight,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final tag in tags)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: Center(
                        child: M3EChip(
                          label: tag.name,
                          type: M3EChipType.filter,
                          selected: tagFilter == tag.id,
                          onPressed: () {
                            ref
                                .read(taskTagFilterProvider.notifier)
                                .set(tagFilter == tag.id ? null : tag.id);
                            _syncUrl();
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: SpringSwitcher(
              switchKey: ValueKey('$filter|$listFilter|$tagFilter'),
              child: tasks.isEmpty
                  ? _EmptyState(filter: filter)
                  : AppWindowBuilder(
                      builder: (context, constraints, size) {
                        // Reordering is only offered on compact windows and
                        // when the unfiltered feed contains every task; a
                        // filtered subset has no stable global order.
                        if (size.isWide ||
                            filter != TaskFilter.all ||
                            tagFilter != null ||
                            listFilter != null ||
                            _selecting) {
                          return AppResponsiveList(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                            itemCount: tasks.length,
                            itemBuilder: _taskItem,
                          );
                        }
                        return ReorderableListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                          itemCount: tasks.length,
                          onReorderItem: _reorderTasks,
                          itemBuilder: (context, i) => Padding(
                            key: ValueKey('task-${tasks[i].id}'),
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _taskItem(context, i),
                          ),
                        );
                      },
                    ),
            ),
          ),
          if (_selecting)
            SelectionActionBar(
              count: _selected.length,
              primaryLabel: l10n.bulkComplete,
              icon: M3EIcons.check_circle,
              onPrimary: _bulkComplete,
              onDelete: _bulkDelete,
              onClear: _clearSelection,
            ),
        ],
      ),
    );
  }

  Future<void> _toggle(WidgetRef ref, Task task) async {
    final repo = ref.read(taskRepositoryProvider);
    if (task.completedAt != null) {
      await repo.reopen(task.id);
    } else {
      await repo.complete(task.id);
    }
  }

  Future<void> _createList(BuildContext context, WidgetRef ref) async {
    final name = await M3EDialog.show<String>(
      context,
      dialog: const _ListNameDialog(isNew: true),
    );
    if (name == null || name.trim().isEmpty) return;
    await ref
        .read(taskListRepositoryProvider)
        .create(name: name.trim(), color: 0xFF2DD4A8);
    if (context.mounted) {
      M3ESnackbar.show(
        context,
        message: AppLocalizations.of(context).listCreated,
      );
    }
  }
}

/// Inline list manager: rename or delete lists without leaving the Tasks tab.
class _ListManagerSheet extends ConsumerWidget {
  const _ListManagerSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final lists = ref.watch(allTaskListsProvider).value ?? const [];
    if (lists.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          l10n.newList,
          style: theme.typography.baseline.bodyMedium.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      itemCount: lists.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final list = lists[i];
        return ListTile(
          key: ValueKey('list-row-${list.id}'),
          title: Text(list.name),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              M3EIconButton(
                variant: M3EIconButtonVariant.standard,
                icon: const Icon(M3EIcons.edit_outlined),
                tooltip: l10n.renameList,
                onPressed: () async {
                  final name = await M3EDialog.show<String>(
                    context,
                    dialog: _ListNameDialog(isNew: false, initial: list.name),
                  );
                  if (name == null || name.trim().isEmpty) return;
                  await ref
                      .read(taskListRepositoryProvider)
                      .update(list.copyWith(name: name.trim()));
                },
              ),
              M3EIconButton(
                variant: M3EIconButtonVariant.standard,
                icon: const Icon(M3EIcons.delete_outline),
                tooltip: l10n.delete,
                onPressed: () async {
                  final confirmed = await M3EDialog.show<bool>(
                    context,
                    dialog: M3EDialog(
                      title: l10n.deleteListTitle,
                      content: Text(l10n.deleteListBody),
                      actions: [
                        M3EButton(
                          style: M3EButtonStyle.text,
                          onPressed: () => Navigator.of(context).pop(false),
                          label: Text(l10n.cancel),
                        ),
                        M3EButton(
                          key: const ValueKey('list-delete-confirm'),
                          onPressed: () => Navigator.of(context).pop(true),
                          label: Text(l10n.delete),
                        ),
                      ],
                    ),
                  );
                  if (confirmed != true) return;
                  await ref.read(taskListRepositoryProvider).delete(list.id);
                  if (ref.read(taskListFilterProvider) == list.id) {
                    ref.read(taskListFilterProvider.notifier).set(null);
                    if (!context.mounted) return;
                    RouteQuery.replace(context, updates: {'list': null});
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Small text dialog used for both creating and renaming a list.
class _ListNameDialog extends StatefulWidget {
  const _ListNameDialog({required this.isNew, this.initial});

  final bool isNew;
  final String? initial;

  @override
  State<_ListNameDialog> createState() => _ListNameDialogState();
}

class _ListNameDialogState extends State<_ListNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial ?? '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return M3EDialog(
      title: widget.isNew ? l10n.newList : l10n.renameList,
      content: M3ETextField(
        autofocus: true,
        controller: _controller,
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        M3EButton(
          style: M3EButtonStyle.text,
          onPressed: () => Navigator.of(context).pop(),
          label: Text(l10n.cancel),
        ),
        M3EButton(
          key: const ValueKey('list-name-save'),
          onPressed: () => Navigator.of(context).pop(_controller.text),
          label: Text(l10n.save),
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.filter});

  final TaskFilter filter;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final (icon, message) = switch (filter) {
      TaskFilter.today => (M3EIcons.today, l10n.tasksEmptyToday),
      TaskFilter.upcoming => (M3EIcons.calendar_today, l10n.tasksEmptyUpcoming),
      TaskFilter.all => (M3EIcons.checklist, l10n.tasksEmptyAll),
      TaskFilter.done => (M3EIcons.check_circle, l10n.tasksEmptyDone),
    };
    // The FAB is the single primary action on this screen; duplicating its
    // label here would create a second "new task" target for assistive tech.
    return FloatingPills(icon: icon, message: message);
  }
}
