import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/app_format.dart';
import '../../core/l10n/locale_week_start.dart';
import '../../core/layout/app_breakpoints.dart';
import '../../core/router/app_router.dart';
import '../../core/router/route_query.dart';
import '../../core/settings/app_settings_provider.dart';
import '../../core/theme/app_surfaces.dart';
import '../../data/db/app_database.dart';
import '../../domain/date_utils.dart';
import '../../domain/enums.dart';
import '../../domain/schedule.dart';
import '../../l10n/generated/app_localizations.dart';
import '../habits/habit_icons.dart';
import '../habits/habit_providers.dart';
import '../shell/feature_placeholders.dart';
import '../tasks/task_editor_sheet.dart';
import '../tasks/task_providers.dart';

/// Moves a Monday-start week by a whole number of weeks. Pure so navigation
/// arithmetic can be tested without pumping the screen.
DateTime shiftPlannerWeek(DateTime weekStart, int weeks) =>
    DateTime(weekStart.year, weekStart.month, weekStart.day + 7 * weeks);

/// A week-at-a-glance planner built from the same local data as Today, Tasks
/// and Habits. Nothing is stored here: due dates, schedules and check-ins are
/// derived reactively, so edits made anywhere else appear immediately.
class PlannerScreen extends ConsumerStatefulWidget {
  const PlannerScreen({this.initialWeek, super.key});

  /// Week mirrored from `?week=yyyy-MM-dd` in the route query.
  final DateTime? initialWeek;

  @override
  ConsumerState<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends ConsumerState<PlannerScreen> {
  /// Weeks moved from the current one. Keeping an offset (rather than an
  /// absolute date) means a locale or week-start change re-anchors the strip
  /// without losing the user's navigation.
  int _weekOffset = 0;
  bool _weekApplied = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The locale is only available here, after MaterialApp has installed its
    // localizations. Apply a deep-linked week exactly once.
    if (!_weekApplied) {
      _weekApplied = true;
      _applyWeek();
    }
  }

  @override
  void didUpdateWidget(covariant PlannerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialWeek != widget.initialWeek) _applyWeek();
  }

  void _applyWeek() {
    final requested = widget.initialWeek;
    if (requested == null) {
      _weekOffset = 0;
      return;
    }
    final anchor = startOfWeek(
      DateTime.now(),
      firstWeekday: firstWeekdayOf(
        context,
        weekStartsOnMonday: ref
            .read(currentSettingsProvider)
            .weekStartsOnMonday,
      ),
    );
    _weekOffset = (daysBetween(anchor, requested) / 7).round();
  }

  /// Resolves the week start on every build so toggling the setting or the
  /// system language takes effect immediately.
  DateTime get _weekStart => shiftPlannerWeek(
    startOfWeek(
      DateTime.now(),
      firstWeekday: firstWeekdayOf(
        context,
        weekStartsOnMonday: ref.watch(
          currentSettingsProvider.select((s) => s.weekStartsOnMonday),
        ),
      ),
    ),
    _weekOffset,
  );

  void _shiftWeek(int weeks) {
    setState(() => _weekOffset += weeks);
    final anchor = startOfWeek(
      DateTime.now(),
      firstWeekday: firstWeekdayOf(
        context,
        weekStartsOnMonday: ref
            .read(currentSettingsProvider)
            .weekStartsOnMonday,
      ),
    );
    RouteQuery.replace(
      context,
      updates: {'week': formatDate(shiftPlannerWeek(anchor, _weekOffset))},
    );
  }

  Future<void> _addTask(DateTime day) async {
    await showTaskEditor(
      context,
      initialDueAt: DateTime(day.year, day.month, day.day, 9),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final tasks = ref.watch(allTasksProvider).value ?? const <Task>[];
    final habits = ref.watch(activeHabitsProvider).value ?? const <Habit>[];
    final checkins =
        ref.watch(allCheckinsProvider).value ?? const <HabitCheckin>[];

    final todayKey = formatDate(DateTime.now());
    final days = List<DateTime>.generate(
      7,
      (i) => DateTime(_weekStart.year, _weekStart.month, _weekStart.day + i),
    );
    final tasksByDay = <String, List<Task>>{};
    for (final task in tasks) {
      if (task.dueAt == null) continue;
      final key = formatDate(task.dueAt!.toLocal());
      (tasksByDay[key] ??= <Task>[]).add(task);
    }
    final checked = <(int, String)>{
      for (final c in checkins) (c.habitId, c.date),
    };

    final weekLabel = l10n.plannerWeek(AppFormat.monthDay(_weekStart, locale));

    Widget dayCard(DateTime day) {
      final key = formatDate(day);
      final dayTasks = tasksByDay[key] ?? const <Task>[];
      final dayHabits = habits.where((habit) {
        // Quit habits track clean days rather than scheduled check-ins.
        if (habit.kind == HabitKind.quit) return false;
        final schedule = scheduleFromFields(
          type: habit.scheduleType,
          weekdays: habit.weekdays,
          targetPerWeek: habit.targetPerWeek,
        );
        return schedule.isDueOn(day);
      }).toList();

      return Card(
        color: theme.colorScheme.surfaceContainerLow,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      AppFormat.weekdayDay(day, locale),
                      style: theme.typography.emphasized.titleSmall,
                    ),
                  ),
                  if (key == todayKey)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(AppShape.pill),
                      ),
                      child: Text(
                        l10n.plannerToday,
                        style: theme.typography.baseline.labelSmall.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (dayTasks.isEmpty && dayHabits.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    l10n.plannerEmptyDay,
                    style: theme.typography.baseline.bodySmall.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                )
              else ...[
                for (final task in dayTasks)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      task.completedAt == null
                          ? M3EIcons.radio_button_unchecked
                          : M3EIcons.check_circle,
                      size: 20,
                      color: task.completedAt == null
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    title: Text(
                      task.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.baseline.bodyMedium,
                    ),
                    onTap: () => showTaskEditor(context, task: task),
                  ),
                for (final habit in dayHabits)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      habitIconForKey(habit.iconKey),
                      size: 20,
                      color: Color(habit.color),
                    ),
                    title: Text(
                      habit.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.baseline.bodyMedium,
                    ),
                    trailing: Icon(
                      checked.contains((habit.id, key))
                          ? M3EIcons.check
                          : M3EIcons.circle_outlined,
                      size: 18,
                      color: checked.contains((habit.id, key))
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outline,
                    ),
                    onTap: () => context.pushNamed(
                      AppRouteNames.habitDetail,
                      pathParameters: {'id': '${habit.id}'},
                    ),
                  ),
              ],
              const SizedBox(height: 4),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: M3EIconButton(
                  variant: M3EIconButtonVariant.standard,
                  icon: const Icon(M3EIcons.add, size: 20),
                  tooltip: l10n.plannerAddTask,
                  onPressed: () => _addTask(day),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: M3EAppBar.top(
        backgroundColor: Colors.transparent,
        titleText: l10n.navPlanner,
        leading: M3EIconButton(
          variant: M3EIconButtonVariant.standard,
          icon: const Icon(M3EIcons.arrow_back),
          tooltip: l10n.back,
          onPressed: () {
            // The planner is a pushed top-level route; a cold deep link has
            // no previous entry, so fall back to the Today tab.
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.today);
            }
          },
        ),
        actions: const [SearchAction(), SettingsAction()],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                M3EIconButton(
                  variant: M3EIconButtonVariant.standard,
                  icon: const Icon(M3EIcons.arrow_back),
                  tooltip: l10n.plannerPreviousWeek,
                  onPressed: () => _shiftWeek(-1),
                ),
                Expanded(
                  child: Text(
                    weekLabel,
                    textAlign: TextAlign.center,
                    style: theme.typography.emphasized.titleMedium,
                  ),
                ),
                M3EIconButton(
                  variant: M3EIconButtonVariant.standard,
                  icon: const Icon(M3EIcons.arrow_forward),
                  tooltip: l10n.plannerNextWeek,
                  onPressed: () => _shiftWeek(1),
                ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (AppBreakpoints.ofWidth(constraints.maxWidth) ==
                    AppWindowSize.compact) {
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    children: [
                      for (final day in days) ...[
                        dayCard(day),
                        const SizedBox(height: 12),
                      ],
                    ],
                  );
                }
                // Wider windows get a horizontally scrollable week strip;
                // seven fixed-width cards keep their text readable.
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final day in days) ...[
                        SizedBox(width: 260, child: dayCard(day)),
                        const SizedBox(width: 12),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
