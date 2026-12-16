import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/app_format.dart';
import '../../core/l10n/locale_week_start.dart';
import '../../core/platform/logged_async_value.dart';
import '../../core/settings/app_settings_provider.dart';
import '../../core/theme/app_surfaces.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../data/db/app_database.dart';
import '../../domain/date_utils.dart';
import '../../l10n/generated/app_localizations.dart';
import '../habits/habit_providers.dart';
import '../today/selected_day.dart';
import 'planner_activity.dart';

/// Moves a month-start by a whole number of months. Pure.
DateTime shiftPlannerMonth(DateTime monthStart, int months) =>
    DateTime(monthStart.year, monthStart.month + months, 1);

/// Opens the planner as a modal month sheet.
///
/// Returns `true` when the user picked a day (or tapped Today), so the caller
/// can switch to the Today tab. Returns `false`/`null` when dismissed.
Future<bool> showPlannerSheet(BuildContext context) async {
  final picked = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => const PlannerSheet(),
  );
  return picked ?? false;
}

/// Month-only calendar used to pick which day the Today dashboard shows.
///
/// Nothing is edited here: days carry a dot when a habit is scheduled,
/// and tapping a day selects it and closes the sheet. Swipe left/right to page
/// through months; the "Today" button returns to the real today.
class PlannerSheet extends ConsumerStatefulWidget {
  const PlannerSheet({super.key});

  @override
  ConsumerState<PlannerSheet> createState() => _PlannerSheetState();
}

class _PlannerSheetState extends ConsumerState<PlannerSheet> {
  /// Months moved from the month of the day currently shown on Today.
  int _monthOffset = 0;

  DateTime _monthStart(DateTime anchor) =>
      shiftPlannerMonth(DateTime(anchor.year, anchor.month, 1), _monthOffset);

  void _shiftMonth(int months) {
    if (months == 0) return;
    setState(() => _monthOffset += months);
  }

  void _onHorizontalSwipe(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity.abs() < 200) return;
    // Swipe left -> next month, swipe right -> previous.
    _shiftMonth(velocity < 0 ? 1 : -1);
  }

  void _pick(DateTime day) {
    ref.read(selectedDayProvider.notifier).select(day);
    Navigator.of(context).pop(true);
  }

  void _goToday() {
    ref.read(selectedDayProvider.notifier).resetToToday();
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final firstWeekday = firstWeekdayOf(
      context,
      weekStartsOnMonday: ref.watch(
        currentSettingsProvider.select((s) => s.weekStartsOnMonday),
      ),
    );
    final selectedDay = ref.watch(selectedDayValueProvider);
    final today = dateOnly(DateTime.now());
    final monthStart = _monthStart(selectedDay);

    final habits =
        ref.watch(activeHabitsProvider).loggedValue ?? const <Habit>[];
    bool hasActivity(DateTime day) =>
        habits.any((habit) => habitIsDueOn(habit, day));

    final daysInMonth = DateTime(monthStart.year, monthStart.month + 1, 0).day;
    final leadingBlanks =
        (DateTime(monthStart.year, monthStart.month, 1).weekday -
            firstWeekday +
            7) %
        7;

    final weekdayLabels = [
      for (var i = 0; i < 7; i++)
        AppFormat.weekday(DateTime(2024, 1, firstWeekday + i), locale),
    ];

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppShape.panel),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 12,
          bottom: 16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag handle.
            Container(
              width: 32,
              height: 4,
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurfaceVariant.withValues(
                  alpha: 0.4,
                ),
                borderRadius: BorderRadius.circular(AppShape.pill),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    AppFormat.monthYear(monthStart, locale),
                    style: theme.typography.emphasized.titleMedium,
                  ),
                ),
                // A single-pointer alternative to the horizontal swipe.
                AppIconButton(
                  variant: M3EIconButtonVariant.standard,
                  icon: const Icon(M3EIcons.chevron_left),
                  tooltip: l10n.previousMonth,
                  onPressed: () => _shiftMonth(-1),
                ),
                AppIconButton(
                  variant: M3EIconButtonVariant.standard,
                  icon: const Icon(M3EIcons.chevron_right),
                  tooltip: l10n.nextMonth,
                  onPressed: () => _shiftMonth(1),
                ),
                const SizedBox(width: 8),
                M3EButton.tonal(
                  onPressed: _goToday,
                  child: Text(l10n.plannerToday),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final label in weekdayLabels)
                  Expanded(
                    child: Center(
                      child: Text(
                        label,
                        style: theme.typography.baseline.labelSmall.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragEnd: _onHorizontalSwipe,
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                itemCount: leadingBlanks + daysInMonth,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  // M3 minimum target height. Width is bounded by 7 columns
                  // on a 320dp sheet (~41dp); the whole cell is the target.
                  mainAxisExtent: 48,
                ),
                itemBuilder: (context, index) {
                  if (index < leadingBlanks) return const SizedBox.shrink();
                  final day = DateTime(
                    monthStart.year,
                    monthStart.month,
                    index - leadingBlanks + 1,
                  );
                  return _DayCell(
                    day: day,
                    isSelected: formatDate(day) == formatDate(selectedDay),
                    isToday: formatDate(day) == formatDate(today),
                    hasActivity: hasActivity(day),
                    theme: theme,
                    onTap: () => _pick(day),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One tappable day in the month grid.
class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.isSelected,
    required this.isToday,
    required this.hasActivity,
    required this.theme,
    required this.onTap,
  });

  final DateTime day;
  final bool isSelected;
  final bool isToday;
  final bool hasActivity;
  final M3EThemeData theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = theme.colorScheme;
    final foreground = isSelected ? scheme.onPrimary : scheme.onSurface;
    return Semantics(
      button: true,
      selected: isSelected,
      label: AppFormat.monthDayYear(
        day,
        Localizations.localeOf(context).toLanguageTag(),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          // The whole cell is the touch target; the circle is visual only.
          child: Center(
            child: SizedBox(
              width: 40,
              height: 40,
              child: Material(
                color: isSelected ? scheme.primary : Colors.transparent,
                shape: CircleBorder(
                  side: isToday && !isSelected
                      ? BorderSide(color: scheme.primary, width: 1.5)
                      : BorderSide.none,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${day.day}',
                            style:
                                (isToday || isSelected
                                        ? theme.typography.emphasized.bodyMedium
                                        : theme.typography.baseline.bodyMedium)
                                    .copyWith(color: foreground),
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Container(
                        width: 4,
                        height: 4,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: hasActivity
                              ? (isSelected ? scheme.onPrimary : scheme.primary)
                              : Colors.transparent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
