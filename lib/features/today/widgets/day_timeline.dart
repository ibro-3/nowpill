import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../../../core/format/app_format.dart';
import '../../../core/motion/spring_entrance.dart';
import '../../../core/theme/app_identity.dart';
import '../../../core/widgets/check_pill.dart';
import '../../../core/widgets/section_header.dart';
import '../../../data/db/app_database.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../habits/habit_icons.dart';

/// One time-of-day group in the Today timeline.
class TimelineSection {
  const TimelineSection({required this.part, required this.habits});

  /// Which part of the day this section covers.
  final DayPart part;

  /// Due habits in this part, already ordered for display.
  final List<Habit> habits;
}

/// Which part of the day [minutes] (since local midnight) belongs to.
///
/// Clock boundaries: morning is before noon, afternoon runs to 17:00 and
/// evening covers the rest of the day. The early hours stay in morning so the
/// timeline still reads chronologically from top to bottom.
DayPart _dayPartFor(int? minutes) {
  if (minutes == null) return DayPart.anytime;
  final hour = minutes ~/ 60;
  if (hour < 12) return DayPart.morning;
  if (hour < 17) return DayPart.afternoon;
  return DayPart.evening;
}

/// Groups [due] habits into day parts using each habit's reminder.
///
/// [reminderMinutes] maps habit id to minutes since local midnight (null when
/// the habit has no reminder). Within a part, habits sort by reminder time and
/// then by their own order, so the timeline reads like a routine. Empty parts
/// are omitted and parts keep the [DayPart] declaration order.
List<TimelineSection> buildTimeline(
  List<Habit> due,
  Map<int, int?> reminderMinutes,
) {
  final grouped = <DayPart, List<Habit>>{};
  for (final habit in due) {
    (grouped[_dayPartFor(reminderMinutes[habit.id])] ??= <Habit>[]).add(habit);
  }
  for (final habits in grouped.values) {
    habits.sort((a, b) {
      final aMinute = reminderMinutes[a.id];
      final bMinute = reminderMinutes[b.id];
      if (aMinute != bMinute) {
        if (aMinute == null) return 1;
        if (bMinute == null) return -1;
        return aMinute.compareTo(bMinute);
      }
      final byOrder = a.sortOrder.compareTo(b.sortOrder);
      return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
    });
  }
  return [
    for (final part in DayPart.values)
      if (grouped[part] case final habits?)
        TimelineSection(part: part, habits: habits),
  ];
}

/// The day as a routine: one [SectionHeader] per day part, one row per habit.
///
/// Each non-empty part enters on the house spring stagger (60ms per section,
/// capped at 180ms). The Today dashboard supplies its full interactive habit
/// tile through [itemBuilder]; without one the timeline draws a compact row
/// whose check pill calls [onCheck].
class DayTimeline extends StatelessWidget {
  const DayTimeline({
    required this.sections,
    required this.onCheck,
    this.itemBuilder,
    super.key,
  });

  /// Non-empty day-part groups, in display order.
  final List<TimelineSection> sections;

  /// Checks a habit in (or completes a measurable habit's goal).
  final ValueChanged<Habit> onCheck;

  /// Builds one habit row, receiving that row's check action.
  ///
  /// The dashboard passes its habit tile here so steppers, swipe and mood keep
  /// working inside the timeline; the timeline owns only the grouping and the
  /// entrance.
  final Widget Function(
    BuildContext context,
    Habit habit,
    VoidCallback onCheck,
  )?
  itemBuilder;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (sections.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < sections.length; i++)
          SpringEntrance(
            key: ValueKey('timeline-section-${sections[i].part.name}'),
            index: i,
            child: Padding(
              padding: EdgeInsets.only(
                bottom: i == sections.length - 1 ? 0 : 12,
              ),
              child: _TimelineSectionBody(
                section: sections[i],
                onCheck: onCheck,
                itemBuilder: itemBuilder,
                label: _labelFor(l10n, sections[i].part),
              ),
            ),
          ),
      ],
    );
  }
}

String _labelFor(AppLocalizations l10n, DayPart part) => switch (part) {
  DayPart.morning => l10n.dayPartMorning,
  DayPart.afternoon => l10n.dayPartAfternoon,
  DayPart.evening => l10n.dayPartEvening,
  DayPart.anytime => l10n.dayPartAnytime,
};

class _TimelineSectionBody extends StatelessWidget {
  const _TimelineSectionBody({
    required this.section,
    required this.onCheck,
    required this.label,
    this.itemBuilder,
  });

  final TimelineSection section;
  final ValueChanged<Habit> onCheck;
  final String label;
  final Widget Function(
    BuildContext context,
    Habit habit,
    VoidCallback onCheck,
  )?
  itemBuilder;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          label: label,
          trailing: Text(
            '${section.habits.length}',
            style: theme.typography.emphasized.labelMedium.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < section.habits.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _rowFor(context, section.habits[i]),
        ],
      ],
    );
  }

  Widget _rowFor(BuildContext context, Habit habit) {
    void check() => onCheck(habit);
    return itemBuilder?.call(context, habit, check) ??
        _TimelineHabitRow(habit: habit, onCheck: check);
  }
}

/// Compact fallback row: icon, name, reminder time and the signature pill.
class _TimelineHabitRow extends StatelessWidget {
  const _TimelineHabitRow({required this.habit, required this.onCheck});

  final Habit habit;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final reminder = habit.reminderTime?.toLocal();
    return M3ECard(
      key: ValueKey('timeline-habit-${habit.id}'),
      variant: M3ECardVariant.filled,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(
            habitIconForKey(habit.iconKey),
            size: 20,
            color: theme.colorScheme.onSurfaceVariant,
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
                  style: theme.typography.baseline.titleMedium.copyWith(
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                if (reminder != null)
                  Text(
                    AppFormat.timeOfDay(
                      context,
                      reminder.hour * 60 + reminder.minute,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.baseline.bodySmall.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          CheckPill(
            checked: false,
            activeColor: Color(habit.color),
            onChanged: (_) => onCheck(),
            semanticLabel: l10n.checkInHabit(habit.name),
          ),
        ],
      ),
    );
  }
}
