import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../data/db/app_database.dart';
import 'task_editor_sheet.dart';
import 'task_providers.dart';

/// Hosts the task editor sheet for the deep link `/tasks/:id`.
///
/// Editors are sheets on compact windows, but a deep link must still work from
/// a cold start. The host resolves the id against the live task stream, opens
/// the same editor a tap would, and returns to the Tasks tab when it closes.
class TaskEditorRouteHost extends ConsumerStatefulWidget {
  const TaskEditorRouteHost({required this.taskId, super.key});

  final int taskId;

  @override
  ConsumerState<TaskEditorRouteHost> createState() =>
      _TaskEditorRouteHostState();
}

class _TaskEditorRouteHostState extends ConsumerState<TaskEditorRouteHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    if (!mounted) return;
    final tasks = ref.read(allTasksProvider).value ?? const <Task>[];
    Task? task;
    for (final candidate in tasks) {
      if (candidate.id == widget.taskId) {
        task = candidate;
        break;
      }
    }
    if (task == null) {
      _leave();
      return;
    }
    await showTaskEditor(context, task: task);
    if (mounted) _leave();
  }

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.tasks);
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
