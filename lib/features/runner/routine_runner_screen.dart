import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/app_format.dart';
import '../../core/motion/shape_morph.dart';
import '../../core/motion/spring_switcher.dart';
import '../../core/platform/haptics.dart';
import '../../core/platform/logged_async_value.dart';
import '../../core/router/app_router.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/rolling_number.dart';
import '../../core/widgets/spring_progress.dart';
import '../../data/repositories/providers.dart';
import '../../domain/date_utils.dart';
import '../../l10n/generated/app_localizations.dart';
import '../habits/habit_icons.dart';
import '../habits/habit_providers.dart';
import '../today/selected_day.dart';
import '../today/today_providers.dart';
import '../today/today_view_model.dart';
import 'runner_steps.dart';
import 'widgets/habit_timer_card.dart';

/// Guided one-habit-at-a-time flow through a routine's remaining habits
/// today. Done writes the check-in (measurable habits complete their goal)
/// and advances; Skip advances without writing. Finishing lands on a calm
/// summary — the all-done celebration stays on Today, the product's hero.
class RoutineRunnerScreen extends ConsumerStatefulWidget {
  const RoutineRunnerScreen({required this.routineId, super.key});

  /// Local routine id, or -1 for Unrouted habits.
  final int routineId;

  @override
  ConsumerState<RoutineRunnerScreen> createState() =>
      _RoutineRunnerScreenState();
}

class _RoutineRunnerScreenState extends ConsumerState<RoutineRunnerScreen> {
  final Set<int> _skipped = {};

  /// Steps when the run started; captured once so finishing the last step
  /// (which empties the derived step list) still reads as a finish.
  int? _totalSteps;

  Future<void> _done(TodayHabit item) async {
    await ref
        .read(habitRepositoryProvider)
        .checkIn(
          item.habit.id,
          formatDate(ref.read(selectedDayValueProvider)),
          amount: item.targetAmount,
        );
    ref.read(hapticsProvider).light();
  }

  void _skip(int habitId) => setState(() => _skipped.add(habitId));

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.today);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final vm = ref.watch(todayViewModelProvider);
    final steps = computeRunnerSteps(
      habits: vm.habits,
      routineId: widget.routineId,
    );
    _totalSteps ??= steps.isEmpty ? null : steps.length;
    final total = _totalSteps ?? 0;

    final remaining = steps
        .where((s) => !_skipped.contains(s.habit.id))
        .toList();
    final current = remaining.isEmpty ? null : remaining.first;
    final resolved = total - remaining.length;
    final progress = total == 0 ? 0.0 : resolved / total;

    final routines = ref.watch(allRoutinesProvider).loggedValue ?? const [];
    String? routineName;
    for (final routine in routines) {
      if (routine.id == widget.routineId) routineName = routine.name;
    }

    final Object switchKey;
    final Widget body;
    if (current != null) {
      switchKey = current.habit.id;
      body = _RunnerStep(
        item: current,
        onDone: () => _done(current),
        onSkip: () => _skip(current.habit.id),
      );
    } else if (total > 0) {
      switchKey = 'runner-finish';
      body = _RunnerMessage(title: l10n.runnerFinish, onBack: _leave);
    } else {
      switchKey = 'runner-empty';
      body = _RunnerMessage(title: l10n.runnerEmpty, onBack: _leave);
    }

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: M3EAppBar.top(
        titleText: routineName ?? l10n.runnerTitle,
        actions: [
          AppIconButton(
            variant: M3EIconButtonVariant.standard,
            icon: const Icon(M3EIcons.close),
            tooltip: l10n.goToToday,
            onPressed: _leave,
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Expanded(
              // Short windows at large text scale must scroll, not overflow.
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Center(
                      child: SpringSwitcher(switchKey: switchKey, child: body),
                    ),
                  ),
                ),
              ),
            ),
            if (current != null && total > 0) ...[
              SpringWavyProgressBar(
                value: progress,
                semanticsLabel: l10n.runnerStepOf(resolved + 1, total),
                semanticsValue: AppFormat.percentFromFraction(
                  progress,
                  Localizations.localeOf(context).toLanguageTag(),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                l10n.runnerStepOf(resolved + 1, total),
                style: theme.typography.baseline.bodyMedium.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One runner step: big morphing icon, emphasized name, streak, and the
/// Done / Skip actions.
class _RunnerStep extends ConsumerWidget {
  const _RunnerStep({
    required this.item,
    required this.onDone,
    required this.onSkip,
  });

  final TodayHabit item;
  final VoidCallback onDone;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final habit = item.habit;
    final color = Color(habit.color);
    final streak = ref.watch(habitStreakProvider(habit.id));

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        MorphingShape(
          from: M3EShapeKind.cookie6Sided,
          to: M3EShapeKind.cookie9Sided,
          active: false,
          size: 120,
          color: color.withValues(alpha: 0.2),
          activeColor: color.withValues(alpha: 0.3),
          childBuilder: (_) => Icon(
            habitIconForKey(habit.iconKey),
            size: 56,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 24),
        Text(
          habit.name,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.typography.emphasized.headlineMedium.copyWith(
            color: theme.colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              M3EIcons.local_fire_department,
              size: 18,
              color: streak.currentStreak > 0
                  ? theme.colorScheme.tertiary
                  : theme.colorScheme.outline,
            ),
            const SizedBox(width: 4),
            RollingNumber(
              value: streak.currentStreak,
              style: theme.typography.emphasized.titleMedium,
              semanticsLabel: l10n.a11yStreak(streak.currentStreak),
            ),
          ],
        ),
        const SizedBox(height: 32),
        // Wrap so the actions reflow instead of overflowing at large text
        // scales on narrow windows.
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 12,
          children: [
            M3EButton.filled(label: Text(l10n.runnerDone), onPressed: onDone),
            M3EButton.tonal(onPressed: onSkip, child: Text(l10n.runnerSkip)),
          ],
        ),
        const SizedBox(height: 24),
        const HabitTimerCard(),
      ],
    );
  }
}

/// Finish/empty summary: a calm soft-burst mark, the message, and the way
/// back to Today.
class _RunnerMessage extends StatelessWidget {
  const _RunnerMessage({required this.title, required this.onBack});

  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        M3EShapeContainer(
          kind: M3EShapeKind.softBurst,
          width: 84,
          height: 84,
          color: theme.colorScheme.primary,
          child: Icon(
            M3EIcons.check,
            size: 40,
            color: theme.colorScheme.onPrimary,
          ),
        ),
        const SizedBox(height: 24),
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.typography.emphasized.headlineSmall.copyWith(
            color: theme.colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 24),
        M3EButton.filled(label: Text(l10n.goToToday), onPressed: onBack),
      ],
    );
  }
}
