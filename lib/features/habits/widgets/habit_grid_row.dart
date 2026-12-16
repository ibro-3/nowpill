import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/logged_async_value.dart';
import '../../../core/theme/app_surfaces.dart';
import '../../../core/widgets/rolling_number.dart';
import '../../../data/db/app_database.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../habit_providers.dart';
import 'year_heatmap.dart';

/// One habit in Grid mode: name, streak + score meta, and its trailing-year
/// heatmap. Tapping anywhere (including a recent heatmap cell) opens the
/// detail screen, where freeze choices and relapse logging live — the grid
/// is an overview, so it never mutates check-ins directly.
class HabitGridRow extends ConsumerWidget {
  const HabitGridRow({required this.habit, required this.onTap, super.key});

  final Habit habit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final streak = ref.watch(habitStreakProvider(habit.id));
    final score = ref.watch(habitScoreProvider(habit.id));
    final schedule = ref.watch(habitScheduleProvider(habit.id));
    final checkins =
        ref.watch(habitCheckinsProvider(habit.id)).loggedValue ??
        const <HabitCheckin>[];
    final relapses =
        ref.watch(habitRelapsesProvider(habit.id)).loggedValue ??
        const <HabitRelapse>[];
    final start = habit.createdAt.toLocal();
    final paused = ref.watch(
      neutralDaysProvider((
        start: start,
        habitUuid: habit.uuid,
        routineUuid: habit.routineUuid,
      )),
    );
    final color = Color(habit.color);
    final scoreInt = score.score.round();

    return M3ECard(
      variant: M3ECardVariant.filled,
      color: AppSurfaces.tint(theme.colorScheme, color),
      border: BorderSide(color: AppSurfaces.accentBorder(color)),
      onPressed: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  habit.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.baseline.titleMedium,
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                M3EIcons.local_fire_department,
                size: 16,
                color: streak.currentStreak > 0
                    ? theme.colorScheme.tertiary
                    : theme.colorScheme.outline,
              ),
              const SizedBox(width: 2),
              RollingNumber(
                value: streak.currentStreak,
                style: theme.typography.baseline.titleMedium,
                semanticsLabel: l10n.a11yStreak(streak.currentStreak),
              ),
              const SizedBox(width: 12),
              Semantics(
                container: true,
                label: l10n.a11yHabitScore(scoreInt),
                child: ExcludeSemantics(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${l10n.habitScore} ',
                        style: theme.typography.baseline.labelLarge.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      RollingNumber(
                        value: scoreInt,
                        style: theme.typography.baseline.labelLarge.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          YearHeatmap(
            checkins: checkins.map((c) => c.date).toSet(),
            streak: streak,
            schedule: schedule,
            startDate: start,
            color: color,
            onToggleDay: (_) => onTap(),
            targetAmount: habit.targetAmount,
            amounts: {
              for (final c in checkins)
                if (c.amount != null) c.date: c.amount!,
            },
            kind: habit.kind,
            relapses: relapses.map((r) => r.date).toSet(),
            pausedDates: paused,
            goalMode: habit.goalMode,
            // The whole row already opens the habit: no button per cell.
            perCellActions: false,
          ),
        ],
      ),
    );
  }
}
