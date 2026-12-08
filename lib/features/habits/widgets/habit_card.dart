import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_week_start.dart';
import '../../../core/motion/shape_morph.dart';
import '../../../core/settings/app_settings_provider.dart';
import '../../../core/theme/app_surfaces.dart';
import '../../../core/widgets/check_pill.dart';
import '../../../core/widgets/floating_score_label.dart';
import '../../../core/widgets/habit_tile_strip.dart';
import '../../../data/db/app_database.dart';
import '../../../domain/date_utils.dart';
import '../../../domain/enums.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../habit_icons.dart';
import '../habit_providers.dart';
import 'streak_odometer.dart';

/// A habit row: icon, name, schedule hint, streak odometer, token count, and
/// the signature check-pill for today's check-in, with a non-interactive
/// tile strip of the last five weeks along the card's bottom edge.
class HabitCard extends ConsumerWidget {
  const HabitCard({
    required this.habit,
    required this.onTap,
    required this.onCheckIn,
    this.onLogRelapse,
    this.selected = false,
    this.onLongPress,
    this.onSkipToday,
    this.floatLabel,
    this.floatToken = 0,
    this.onFloatLabelDone,
    super.key,
  });

  final Habit habit;
  final VoidCallback onTap;
  final VoidCallback onCheckIn;
  final VoidCallback? onLogRelapse;

  /// Transient floating score label (e.g. `+1`) shown above the check
  /// pill after a successful check-in; null when none is active.
  final String? floatLabel;
  final int floatToken;
  final VoidCallback? onFloatLabelDone;

  /// When supplied (non-quit habits only), shows an overflow menu with the
  /// explicit "Skip today" action. An overflow button rather than long-press
  /// so it never conflicts with the Habits tab's long-press multi-select.
  /// Suppressed entirely when the habit is already checked in or skipped
  /// for today: skipping a checked habit would hide the completed check-in
  /// from Today's due list, and re-skipping would make Undo unskip the
  /// original skip.
  final VoidCallback? onSkipToday;

  /// Multi-select state supplied by the Habits screen.
  final bool selected;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = M3ETheme.of(context);
    final streak = ref.watch(habitStreakProvider(habit.id));
    final checkedToday = ref.watch(habitCheckedTodayProvider(habit.id));
    final now = DateTime.now();
    final skips =
        ref.watch(habitSkipsProvider(habit.id)).value ?? const <HabitSkip>[];
    final skippedToday = skips.any((s) => s.date == formatDate(now));
    // Tile-strip data (same sources the streak replay already watches).
    final checkinRows =
        ref.watch(habitCheckinsProvider(habit.id)).value ??
        const <HabitCheckin>[];
    final relapseRows =
        ref.watch(habitRelapsesProvider(habit.id)).value ??
        const <HabitRelapse>[];
    final pausedDates = ref.watch(
      pausedDaysProvider((
        start: habit.createdAt.toLocal(),
        habitUuid: habit.uuid,
        routineUuid: habit.routineUuid,
      )),
    );
    final schedule = ref.watch(habitScheduleProvider(habit.id));
    final firstWeekday = firstWeekdayOf(
      context,
      weekStartsOnMonday: ref.watch(
        currentSettingsProvider.select((s) => s.weekStartsOnMonday),
      ),
    );
    final color = Color(habit.color);
    final isQuit = habit.kind == HabitKind.quit;

    return M3ECard(
      variant: M3ECardVariant.filled,
      // The habit's own color is an accent fill/border, never body text.
      color: checkedToday ? null : AppSurfaces.tint(theme.colorScheme, color),
      border: selected
          ? BorderSide(color: theme.colorScheme.primary, width: 2)
          : checkedToday
          ? null
          : BorderSide(color: AppSurfaces.accentBorder(color)),
      onPressed: onTap,
      onLongPress: onLongPress,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MorphingShape(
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
              ),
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
                          ? AppLocalizations.of(context).habitCleanDays
                          : _scheduleLabel(AppLocalizations.of(context), habit),
                      style: theme.typography.baseline.labelSmall.copyWith(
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
                      StreakOdometer(
                        value: streak.currentStreak,
                        style: theme.typography.emphasized.titleMedium,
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
                          style: theme.typography.baseline.labelSmall.copyWith(
                            color: theme.colorScheme.tertiary,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(width: 12),
              if (onSkipToday != null &&
                  !isQuit &&
                  !checkedToday &&
                  !skippedToday)
                PopupMenuButton<String>(
                  key: ValueKey('habit-skip-menu-${habit.id}'),
                  tooltip: AppLocalizations.of(context)
                      .a11ySkipToday(habit.name),
                  icon: Icon(
                    M3EIcons.more_vert,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  onSelected: (_) => onSkipToday!(),
                  itemBuilder: (context) => [
                    PopupMenuItem<String>(
                      value: 'skip',
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            M3EIcons.skip_next,
                            size: 20,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 12),
                          Text(AppLocalizations.of(context).skipToday),
                        ],
                      ),
                    ),
                  ],
                ),
              if (isQuit)
                Semantics(
                  button: true,
                  label: AppLocalizations.of(context).logRelapseFor(habit.name),
                  child: M3EIconButton(
                    variant: M3EIconButtonVariant.standard,
                    // Relapse is an error state, not the habit's brand color:
                    // light accents on a light surface fail graphic contrast.
                    icon: Icon(M3EIcons.error, color: theme.colorScheme.error),
                    tooltip: AppLocalizations.of(context).logRelapse,
                    onPressed: onLogRelapse ?? onCheckIn,
                  ),
                )
              else
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CheckPill(
                      checked: checkedToday,
                      activeColor: color,
                      onChanged: (_) => onCheckIn(),
                      semanticLabel: checkedToday
                          ? AppLocalizations.of(context)
                                .undoCheckInHabit(habit.name)
                          : AppLocalizations.of(context)
                                .checkInHabit(habit.name),
                    ),
                    if (floatLabel != null)
                      Positioned(
                        top: -14,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: FloatingScoreLabel(
                            key: ValueKey('float-label-$floatToken'),
                            text: floatLabel!,
                            color: color,
                            onDone: onFloatLabelDone ?? () {},
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 10),
          // Bottom-trailing slot: the strip has no container of its own (no
          // card-in-card) and the card corner stays AppShape.card via M3ECard.
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: HabitTileStrip(
              schedule: schedule,
              today: now,
              startDate: habit.createdAt.toLocal(),
              checkins: {for (final c in checkinRows) c.date},
              frozenDates: streak.frozenDates,
              amounts: {
                for (final c in checkinRows)
                  if (c.amount != null) c.date: c.amount!,
              },
              targetAmount: habit.targetAmount,
              skippedDates: {for (final s in skips) s.date},
              pausedDates: pausedDates,
              kind: habit.kind,
              relapses: {for (final r in relapseRows) r.date},
              habitName: habit.name,
              color: color,
              firstWeekday: firstWeekday,
            ),
          ),
        ],
      ),
    );
  }

  String _scheduleLabel(AppLocalizations l10n, Habit h) {
    final base = switch (h.scheduleType) {
      HabitScheduleType.daily => l10n.everyDay,
      HabitScheduleType.weekdays => _weekdayLabel(l10n, h),
      HabitScheduleType.weeklyTarget => l10n.perWeek(h.targetPerWeek ?? 1),
      HabitScheduleType.everyNDays => l10n.everyNDays(h.intervalDays ?? 1),
      HabitScheduleType.monthlyTarget => l10n.perMonth(h.targetPerMonth ?? 1),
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
