import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/app_format.dart';
import '../../../core/motion/shape_morph.dart';
import '../../../core/theme/app_surfaces.dart';
import '../../../core/widgets/check_pill.dart';
import '../../../core/widgets/rolling_number.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../habits/habit_icons.dart';
import '../../habits/habit_providers.dart';
import '../today_view_model.dart';

/// The "what next?" hero card on Today: the first habit still to do, its
/// usual reminder time when it has one, and the signature check-pill.
///
/// A hero surface (little text), so it takes the 32dp extra-large-increased
/// corner step; the habit tint is a fill wash and every foreground keeps an
/// `on *` role, as on the habit rows. Tapping the card opens the habit
/// detail; the pill checks it in without leaving Today.
class UpNextCard extends ConsumerWidget {
  const UpNextCard({
    required this.item,
    required this.onToggle,
    required this.onTap,
    this.onRunRoutine,
    this.runRoutineLabel,
    this.stackedAfterName,
    super.key,
  });

  final TodayHabit item;
  final VoidCallback onToggle;
  final VoidCallback onTap;

  /// Optional "run this routine" affordance (shown only when the caller
  /// passes both the callback and its label).
  final VoidCallback? onRunRoutine;
  final String? runRoutineLabel;

  /// Name of the habit this one is stacked after, when that predecessor is
  /// still due and unchecked today.
  final String? stackedAfterName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final habit = item.habit;
    final color = Color(habit.color);
    final streak = ref.watch(habitStreakProvider(habit.id));

    final reminder = habit.reminderTime;
    final reminderText = reminder == null
        ? null
        : l10n.upNextReminder(
            AppFormat.timeOfDay(
              context,
              reminder.toLocal().hour * 60 + reminder.toLocal().minute,
            ),
          );

    return Semantics(
      container: true,
      label: habit.name,
      child: Container(
        key: const Key('up-next-card'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        decoration: BoxDecoration(
          color: AppSurfaces.tint(theme.colorScheme, color, alpha: 0.1),
          border: Border.all(color: AppSurfaces.accentBorder(color)),
          borderRadius: BorderRadius.circular(AppShape.heroIncreased),
        ),
        // M3: the card is a container of actions, not itself a button with
        // buttons inside. The content region opens the detail; the pill and
        // the routine button are separate actions.
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onTap,
                    child: Row(
                      children: [
                        MorphingShape(
                          from: M3EShapeKind.cookie6Sided,
                          to: M3EShapeKind.cookie9Sided,
                          active: false,
                          size: 56,
                          color: color.withValues(alpha: 0.2),
                          activeColor: color.withValues(alpha: 0.3),
                          childBuilder: (t) => Icon(
                            habitIconForKey(habit.iconKey),
                            size: 28,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.upNext,
                                style: theme.typography.emphasized.labelLarge
                                    .copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                habit.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.typography.emphasized.titleLarge
                                    .copyWith(
                                      color: theme.colorScheme.onSurface,
                                    ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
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
                                    style:
                                        theme.typography.emphasized.titleSmall,
                                    semanticsLabel: l10n.a11yStreak(
                                      streak.currentStreak,
                                    ),
                                  ),
                                  if (reminderText != null) ...[
                                    const SizedBox(width: 10),
                                    Flexible(
                                      child: Text(
                                        reminderText,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme
                                            .typography
                                            .baseline
                                            .bodySmall
                                            .copyWith(
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              if (stackedAfterName != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  l10n.stackAfterName(stackedAfterName!),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.typography.baseline.bodySmall
                                      .copyWith(
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                CheckPill(
                  checked: false,
                  size: 40,
                  activeColor: color,
                  onChanged: (_) => onToggle(),
                  semanticLabel: l10n.checkInHabit(habit.name),
                ),
              ],
            ),
            if (onRunRoutine != null && runRoutineLabel != null) ...[
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: M3EButton.tonal(
                  onPressed: onRunRoutine,
                  child: Text(runRoutineLabel!),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
