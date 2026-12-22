import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/motion/container_transform.dart';
import '../../../core/motion/shape_morph.dart';
import '../../../core/theme/app_surfaces.dart';
import '../../../core/widgets/app_icon_button.dart';
import '../../../core/widgets/check_pill.dart';
import '../../../core/widgets/rolling_number.dart';
import '../../../data/db/app_database.dart';
import '../../../domain/enums.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../habit_icons.dart';
import '../habit_providers.dart';
import 'habit_timer_sheet.dart';
import 'habit_week_strip.dart';

/// A habit row: icon, name, schedule hint, streak odometer, token count, and
/// the signature check-pill for today's check-in.
class HabitCard extends ConsumerWidget {
  const HabitCard({
    required this.habit,
    required this.onTap,
    required this.onCheckIn,
    this.onSelectDay,
    this.onLogRelapse,
    this.showAction = true,
    this.selected = false,
    this.onLongPress,
    super.key,
  });

  final Habit habit;
  final VoidCallback onTap;
  final VoidCallback onCheckIn;

  /// Backfills (or clears) a past day tapped in the week strip.
  final ValueChanged<DateTime>? onSelectDay;
  final VoidCallback? onLogRelapse;

  /// Whether a quit habit's trailing relapse action is offered.
  ///
  /// The Today dashboard passes false while browsing another day: a visible
  /// button whose handler is a no-op is worse than no button. Classic habits
  /// keep their check pill either way.
  final bool showAction;

  /// Multi-select state supplied by the Habits screen.
  final bool selected;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final streak = ref.watch(habitStreakProvider(habit.id));
    final checkedToday = ref.watch(habitCheckedTodayProvider(habit.id));
    final color = Color(habit.color);
    final isQuit = habit.kind == HabitKind.quit;

    // Captured so a tap can hand the badge geometry to the detail route.
    BuildContext? badgeContext;
    final badge = Builder(
      builder: (context) {
        badgeContext = context;
        return MorphingShape(
          from: M3EShapeKind.cookie6Sided,
          to: M3EShapeKind.cookie9Sided,
          active: checkedToday,
          size: 44,
          color: color.withValues(alpha: 0.18),
          activeColor: color.withValues(alpha: 0.28),
          childBuilder: (t) => Icon(
            habitIconForKey(habit.iconKey),
            size: 22 * (0.96 + 0.04 * t),
            color: theme.colorScheme.onSurfaceVariant,
          ),
        );
      },
    );

    return M3ECard(
      variant: M3ECardVariant.filled,
      // The habit's own color is an accent fill/border, never body text.
      color: checkedToday ? null : AppSurfaces.tint(theme.colorScheme, color),
      border: selected
          ? BorderSide(color: theme.colorScheme.primary, width: 2)
          : checkedToday
          ? null
          : BorderSide(color: AppSurfaces.accentBorder(color)),
      padding: EdgeInsets.zero,
      // M3: a card is either actionable or a container of actions, never
      // both. The card is the container; the content region navigates and
      // the trailing controls remain their own actions.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppShape.card),
                    onTap: () {
                      _publishBadgeSource(badgeContext, checkedToday);
                      onTap();
                    },
                    onLongPress: onLongPress,
                    child: Row(
                      children: [
                        badge,
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                habit.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.typography.baseline.titleMedium,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isQuit
                                    ? AppLocalizations.of(context)
                                          .habitCleanDays
                                    : _scheduleLabel(
                                        AppLocalizations.of(context),
                                        habit,
                                      ),
                                style: theme.typography.baseline.labelSmall
                                    .copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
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
                                      theme.typography.emphasized.titleMedium,
                                  semanticsLabel: l10n.a11yStreak(
                                    streak.currentStreak,
                                  ),
                                ),
                              ],
                            ),
                            if (streak.tokens > 0)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    M3EIcons.ac_unit,
                                    size: 12,
                                    color: theme.colorScheme.tertiary,
                                  ),
                                  const SizedBox(width: 2),
                                  Text(
                                    '${streak.tokens}',
                                    style: theme.typography.baseline.labelSmall
                                        .copyWith(
                                          color: theme.colorScheme.tertiary,
                                        ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (isQuit) ...[
                  if (showAction) ...[
                    const SizedBox(width: 12),
                    Semantics(
                      button: true,
                      label: AppLocalizations.of(context)
                          .logRelapseFor(habit.name),
                      child: AppIconButton(
                        variant: M3EIconButtonVariant.standard,
                        // Relapse is an error state, not the habit's brand color:
                        // light accents on a light surface fail graphic contrast.
                        icon: Icon(
                          M3EIcons.error,
                          color: theme.colorScheme.error,
                        ),
                        tooltip: AppLocalizations.of(context).logRelapse,
                        onPressed: onLogRelapse ?? onCheckIn,
                      ),
                    ),
                  ],
                ] else ...[
                  if (HabitTimerButton.appliesTo(habit)) ...[
                    const SizedBox(width: 4),
                    HabitTimerButton(habit: habit),
                  ],
                  const SizedBox(width: 12),
                  CheckPill(
                    checked: checkedToday,
                    activeColor: color,
                    onChanged: (_) => onCheckIn(),
                    semanticLabel: checkedToday
                        ? AppLocalizations.of(context)
                              .undoCheckInHabit(habit.name)
                        : AppLocalizations.of(context).checkInHabit(habit.name),
                  ),
                ],
              ],
            ),
          ),
          if (!isQuit)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: HabitWeekStrip(
                habit: habit,
                onToggleToday: showAction ? onCheckIn : null,
                onSelectDay: onSelectDay,
                interactive: showAction,
              ),
            ),
        ],
      ),
    );
  }

  /// Records the badge's on-screen rect so the detail route can fly from it.
  ///
  /// The mailbox is consumed once by the route; deep links and cards without a
  /// live badge simply find nothing and use the fade-forwards fallback.
  void _publishBadgeSource(BuildContext? badgeContext, bool checkedToday) {
    final box = badgeContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return;
    ContainerTransformSources.register(
      habit.id,
      ContainerTransformSource(
        rect: box.localToGlobal(Offset.zero) & box.size,
        shape: checkedToday
            ? M3EShapeKind.cookie9Sided
            : M3EShapeKind.cookie6Sided,
        color: Color(habit.color),
        icon: habitIconForKey(habit.iconKey),
      ),
    );
  }

  String _scheduleLabel(AppLocalizations l10n, Habit h) {
    final base = switch (h.scheduleType) {
      HabitScheduleType.daily => l10n.everyDay,
      HabitScheduleType.weekdays => _weekdayLabel(l10n, h),
      HabitScheduleType.weeklyTarget => l10n.perWeek(h.targetPerWeek ?? 1),
      HabitScheduleType.intervalDays => l10n.scheduleEveryDays(
        h.intervalDays ?? 1,
      ),
      HabitScheduleType.monthlyDays => l10n.scheduleMonthDay(h.monthDay ?? 1),
    };
    final target = h.targetAmount;
    if (target == null) return base;
    final fmt = target == target.roundToDouble()
        ? target.toInt().toString()
        : target.toString();
    return '$base · ${l10n.goalPerDay(fmt)}';
  }

  String _weekdayLabel(AppLocalizations l10n, Habit h) {
    final names = [
      l10n.weekdayMon,
      l10n.weekdayTue,
      l10n.weekdayWed,
      l10n.weekdayThu,
      l10n.weekdayFri,
      l10n.weekdaySat,
      l10n.weekdaySun,
    ];
    final days = (h.weekdays ?? [])
        .where((d) => d >= 1 && d <= 7)
        .map((d) => names[d - 1])
        .join(', ');
    return days.isEmpty ? l10n.scheduleWeekdays : days;
  }
}
